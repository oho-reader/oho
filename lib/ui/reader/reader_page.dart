import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../models/comics/comics.dart';
import '../../services/reader/reader.dart';
import '../../services/reader/cache.dart';
import 'reader_controller.dart';
import 'viewport.dart';

/// Owns the chapter cache and composes the temporary reading session.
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
  });

  final ReadingChapter chapter;
  final bool preloadAll;
  final ReadingPosition initialPosition;

  /// Optional save protocol belonging to this chapter, not to the viewport.
  final ReadingProgress? progress;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final VoidCallback? onChooseChapter;
  final bool switchingChapter;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage>
    with WidgetsBindingObserver {
  late int _index;
  late ReaderCache _cache;
  Future<void>? _ready;
  double _pageOffset = 0;
  bool _controlsVisible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
    widget.progress?.report(
      ReadingPosition(
        pageIndex: _index,
        pageOffset: _pageOffset,
        completed: widget.initialPosition.completed,
      ),
    );
    _startCache();
  }

  void _restore() {
    _index = widget.chapter.pageCount <= 0
        ? 0
        : widget.initialPosition.pageIndex.clamp(
            0,
            widget.chapter.pageCount - 1,
          );
    final offset = widget.initialPosition.pageOffset;
    _pageOffset = offset.isFinite ? offset.clamp(0.0, 1.0) : 0;
  }

  void _startCache() {
    _cache = ReaderCache(
      widget.chapter,
      ahead: ref.read(readerControllerProvider).preloadPages,
    );
    _ready = widget.preloadAll ? _cache.prepare() : null;
    if (!widget.preloadAll) _cache.focus(_index);
  }

  void _seek(int index) {
    setState(() {
      _index = index;
      _pageOffset = 0;
    });
    if (!widget.preloadAll) _cache.focus(index);
  }

  void _onPosition(ReadingPosition position) {
    _pageOffset = position.pageOffset;
    widget.progress?.report(position);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) widget.progress?.flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.progress?.flush();
    _cache.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter != widget.chapter ||
        oldWidget.progress != widget.progress) {
      oldWidget.progress?.flush();
    }
    if (oldWidget.chapter != widget.chapter) {
      _cache.dispose();
      _restore();
      _controlsVisible = true;
      _startCache();
    } else if (widget.preloadAll && !oldWidget.preloadAll) {
      _ready = _cache.prepare();
    } else if (!widget.preloadAll && oldWidget.preloadAll) {
      _cache.setAhead(
        ref.read(readerControllerProvider).preloadPages,
        from: _index,
      );
    }
  }

  Widget _readingSurface(ReaderSettings settings) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        Positioned.fill(
          child: SafeArea(
            child: ReaderViewport(
              cache: _cache,
              mode: settings.mode,
              pageIndex: _index,
              pageOffset: _pageOffset,
              onPositionChanged: _onPosition,
              onPageChanged: _seek,
              onToggleControls: () =>
                  setState(() => _controlsVisible = !_controlsVisible),
            ),
          ),
        ),
        if (_controlsVisible)
          Positioned.fill(
            child: _ReaderToolbar(
              title: widget.chapter.title,
              pageIndex: _index,
              pageCount: widget.chapter.pageCount,
              mode: settings.mode,
              onOpenSettings: () => openReaderSettings(context),
              onSeek: _seek,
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
      listenable: _cache,
      builder: (context, child) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(
              value: _cache.pageCount == 0
                  ? 1
                  : _cache.completed / _cache.pageCount,
            ),
            const SizedBox(height: 20),
            Text('正在准备漫画 ${_cache.completed} / ${_cache.pageCount}'),
            const SizedBox(height: 8),
            const Text('整章图片准备完成后开始阅读'),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(readerControllerProvider);
    ref.listen(readerControllerProvider, (previous, next) {
      if (!widget.preloadAll && previous?.preloadPages != next.preloadPages) {
        _cache.setAhead(next.preloadPages, from: _index);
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
      future: _ready,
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
