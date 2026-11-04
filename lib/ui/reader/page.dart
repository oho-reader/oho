import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/reading.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/view_model.dart';
import 'package:oho/ui/reader/preferences.dart';
import 'package:oho/ui/reader/viewport.dart';

/// Composes reading controls and the viewport, borrowing the VM-owned cache.
class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage({
    super.key,
    required this.chapter,
    this.preloadAll = false,
    this.initialPosition = const ReadingPosition(),
    this.progress,
    this.onPreviousChapter,
    this.onNextChapter,
    this.onChooseChapter,
    this.switchingChapter = false,
    this.hasPreviousChapter,
    this.hasNextChapter,
  });

  final ChapterContent chapter;
  final bool preloadAll;
  final ReadingPosition initialPosition;

  /// Optional save protocol belonging to this chapter, not to the viewport.
  final ReadingProgress? progress;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final VoidCallback? onChooseChapter;
  final bool switchingChapter;
  final bool? hasPreviousChapter;
  final bool? hasNextChapter;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage>
    with WidgetsBindingObserver {
  late final ReaderViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewModel = ReaderViewModel(
      log: ref.read(appLogProvider),
      chapter: widget.chapter,
      initialPosition: widget.initialPosition,
      progress: widget.progress,
      preloadAll: widget.preloadAll,
      ahead: ref.read(readerSettingsProvider).preloadPages,
    )..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _viewModel.flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _viewModel.removeListener(_changed);
    _viewModel.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _viewModel.update(
      chapter: widget.chapter,
      initialPosition: widget.initialPosition,
      progress: widget.progress,
      preloadAll: widget.preloadAll,
      ahead: ref.read(readerSettingsProvider).preloadPages,
    );
  }

  Widget _readingSurface(ReaderSettings settings) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        Positioned.fill(
          child: SafeArea(
            child: ReaderViewport(
              cache: _viewModel.cache,
              mode: settings.mode,
              pageIndex: _viewModel.index,
              pageOffset: _viewModel.pageOffset,
              onPositionChanged: _viewModel.reportPosition,
              onPageChanged: _viewModel.seek,
              onToggleControls: _viewModel.toggleControls,
              controlsVisible: _viewModel.controlsVisible,
              switchingChapter: widget.switchingChapter,
              hasPreviousChapter: widget.hasPreviousChapter,
              hasNextChapter: widget.hasNextChapter,
              onPreviousChapter: widget.onPreviousChapter,
              onNextChapter: widget.onNextChapter,
            ),
          ),
        ),
        if (_viewModel.controlsVisible)
          Positioned.fill(
            child: _ReaderToolbar(
              title: widget.chapter.title,
              pageIndex: _viewModel.index,
              pageCount: widget.chapter.pageCount,
              mode: settings.mode,
              onOpenSettings: () => openReaderSettings(context),
              onSeek: _viewModel.seek,
              onPreviousChapter: widget.onPreviousChapter,
              onNextChapter: widget.onNextChapter,
              onChooseChapter: widget.onChooseChapter,
              switchingChapter: widget.switchingChapter,
            ),
          ),
      ],
    ),
  );

  Widget _preparing() => Scaffold(
    appBar: AppBar(title: Text(widget.chapter.title)),
    body: ListenableBuilder(
      listenable: _viewModel.cache,
      builder: (context, child) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(
              value: _viewModel.cache.pageCount == 0
                  ? 1
                  : _viewModel.cache.completed / _viewModel.cache.pageCount,
            ),
            const SizedBox(height: 20),
            Text(
              '正在准备漫画 ${_viewModel.cache.completed} / ${_viewModel.cache.pageCount}',
            ),
            const SizedBox(height: 8),
            const Text('整章图片准备完成后开始阅读'),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(readerSettingsProvider);
    ref.listen(readerSettingsProvider, (previous, next) {
      if (!widget.preloadAll && previous?.preloadPages != next.preloadPages) {
        _viewModel.setAhead(next.preloadPages);
      }
    });
    if (widget.chapter.pageCount <= 0) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.chapter.title)),
        body: const Center(child: Text('本章没有可读取的图片')),
      );
    }
    if (!widget.preloadAll) return _readingSurface(settings);
    return FutureBuilder<void>(
      future: _viewModel.ready,
      builder: (context, snapshot) =>
          snapshot.connectionState == ConnectionState.done
          ? _readingSurface(settings)
          : _preparing(),
    );
  }
}

class _ReaderToolbar extends StatelessWidget {
  const _ReaderToolbar({
    required this.title,
    required this.pageIndex,
    required this.pageCount,
    required this.mode,
    required this.onOpenSettings,
    required this.onSeek,
    this.onPreviousChapter,
    this.onNextChapter,
    this.onChooseChapter,
    this.switchingChapter = false,
  });

  final String title;
  final int pageIndex;
  final int pageCount;
  final ReadingMode mode;
  final VoidCallback onOpenSettings;
  final ValueChanged<int> onSeek;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final VoidCallback? onChooseChapter;
  final bool switchingChapter;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Material(
          color: const Color(0xE6222222),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  const BackButton(color: Colors.white),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                  if (onChooseChapter != null)
                    IconButton(
                      tooltip: '章节',
                      onPressed: switchingChapter ? null : onChooseChapter,
                      icon: const Icon(Icons.list, color: Colors.white),
                    ),
                  IconButton(
                    tooltip: '阅读器设置',
                    onPressed: onOpenSettings,
                    icon: const Icon(
                      Icons.settings_outlined,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Material(
          color: const Color(0xE6222222),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                if (onPreviousChapter != null)
                  IconButton(
                    tooltip: '上一章',
                    onPressed: switchingChapter ? null : onPreviousChapter,
                    icon: const Icon(Icons.skip_previous, color: Colors.white),
                  ),
                Expanded(
                  child: Directionality(
                    textDirection: mode == ReadingMode.rightToLeft
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: Slider(
                      value: pageIndex.toDouble(),
                      max: pageCount > 1 ? (pageCount - 1).toDouble() : 1,
                      divisions: pageCount > 1 ? pageCount - 1 : null,
                      label: '${pageIndex + 1}',
                      semanticFormatterCallback: (value) =>
                          '第 ${value.round() + 1} 页',
                      onChanged: pageCount > 1
                          ? (value) => onSeek(value.round())
                          : null,
                    ),
                  ),
                ),
                Text(
                  '${pageIndex + 1} / $pageCount',
                  style: const TextStyle(color: Colors.white),
                ),
                if (onNextChapter != null)
                  IconButton(
                    tooltip: '下一章',
                    onPressed: switchingChapter ? null : onNextChapter,
                    icon: const Icon(Icons.skip_next, color: Colors.white),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
