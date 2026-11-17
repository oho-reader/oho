import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/data/services/images/save_image.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/reader_view_model.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';
import 'package:oho/ui/reader/reader_viewport.dart';

/// Composes reading controls and the viewport, borrowing the VM-owned cache.
class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage({
    super.key,
    required this.chapter,
    this.comic,
    this.chapterId,
    this.preloadAll = false,
    this.initialPosition = const ReadingPosition(),
    this.onPositionChanged,
    this.onPreviousChapter,
    this.onNextChapter,
    this.onChooseChapter,
    this.switchingChapter = false,
    this.hasPreviousChapter,
    this.hasNextChapter,
    this.previousChapterTitle,
    this.nextChapterTitle,
  });

  final ChapterContent chapter;
  final ComicSummary? comic;
  final String? chapterId;
  final bool preloadAll;
  final ReadingPosition initialPosition;

  final ValueChanged<ReadingPosition>? onPositionChanged;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final VoidCallback? onChooseChapter;
  final bool switchingChapter;
  final bool? hasPreviousChapter;
  final bool? hasNextChapter;
  final String? previousChapterTitle;
  final String? nextChapterTitle;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage> {
  late final ReaderViewModel _viewModel;
  List<int> _visiblePages = [];
  bool _imageBusy = false;
  Map<String, Object?> get _diagnostic => {
    'sourceId': widget.comic?.sourceId,
    'comicId': widget.comic?.id,
    'comicTitle': widget.comic?.title,
    'chapterId': widget.chapterId,
  };

  Future<void> _imageActions() async {
    if (_imageBusy || widget.switchingChapter) return;
    setState(() => _imageBusy = true);
    try {
      await _showImageActions();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _imageBusy = false);
    }
  }

  Future<void> _showImageActions() async {
    final chapter = widget.chapter;
    final chapterId = widget.chapterId;
    var index = _viewModel.index;
    final visible =
        ref.read(readerSettingsProvider).mode != ReadingMode.continuous ||
            _visiblePages.isEmpty
        ? [index]
        : _visiblePages;
    if (!visible.contains(index)) index = visible.first;
    final comic = widget.comic;
    final canFavorite =
        comic != null && comic.sourceId != 'local' && chapterId != null;
    ImageFavorite favorite(int page) => ImageFavorite(
      comic: comic!,
      chapterId: chapterId!,
      chapterTitle: chapter.title,
      pageIndex: page,
      addedAt: DateTime.now(),
    );
    final repository = canFavorite
        ? ref.read(imageFavoritesRepositoryProvider)
        : null;
    var collected =
        repository != null && await repository.contains(favorite(index));
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('第 ${index + 1} 页'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (visible.length > 1)
                DropdownButton<int>(
                  value: index,
                  isExpanded: true,
                  items: [
                    for (final page in visible)
                      DropdownMenuItem(
                        value: page,
                        child: Text('第 ${page + 1} 页'),
                      ),
                  ],
                  onChanged: (page) async {
                    if (page == null) return;
                    final selected =
                        repository != null &&
                        await repository.contains(favorite(page));
                    if (context.mounted) {
                      update(() {
                        index = page;
                        collected = selected;
                      });
                    }
                  },
                ),
              if (canFavorite)
                ListTile(
                  leading: Icon(
                    collected ? Icons.bookmark : Icons.bookmark_border,
                  ),
                  title: Text(collected ? '取消收藏' : '收藏图片'),
                  onTap: () =>
                      Navigator.pop(context, collected ? 'remove' : 'add'),
                ),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('下载图片'),
                onTap: () => Navigator.pop(context, 'download'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    var message = '';
    if (action == 'add') {
      await repository!.add(favorite(index), () => chapter.readPage(index));
      message = '图片已收藏';
    } else if (action == 'remove') {
      await repository!.remove(favorite(index));
      message = '已取消收藏';
    } else if (await saveReaderImage(await chapter.readPage(index))) {
      message = '图片已保存';
    }
    if (mounted && message.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void initState() {
    super.initState();
    _viewModel = ReaderViewModel(
      log: ref.read(appLogProvider),
      diagnostic: _diagnostic,
      chapter: widget.chapter,
      initialPosition: widget.initialPosition,
      onPositionChanged: widget.onPositionChanged,
      preloadAll: widget.preloadAll,
      ahead: ref.read(readerSettingsProvider).preloadPages,
    )..addListener(_changed);
    _recordOpened();
  }

  void _recordOpened() {
    final comic = widget.comic;
    final chapterId = widget.chapterId;
    if (comic == null || chapterId == null) return;
    final following = ref.read(followingRepositoryProvider);
    final log = ref.read(appLogProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await following?.opened(comic.identity, chapterId);
      } catch (error, stack) {
        log.failure(
          'following',
          'Mark chapter opened failed',
          error,
          stack,
          sourceId: comic.sourceId,
          fields: {
            'comicId': comic.id,
            'comicTitle': comic.title,
            'chapterId': chapterId,
          },
        );
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法保存追更阅读状态：$error')));
        }
      }
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _viewModel.removeListener(_changed);
    _viewModel.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.comic?.identity.key != widget.comic?.identity.key ||
        oldWidget.chapterId != widget.chapterId) {
      _recordOpened();
    }
    _viewModel.update(
      diagnostic: _diagnostic,
      chapter: widget.chapter,
      initialPosition: widget.initialPosition,
      onPositionChanged: widget.onPositionChanged,
      preloadAll: widget.preloadAll,
      ahead: ref.read(readerSettingsProvider).preloadPages,
    );
  }

  Widget _readingSurface(ReaderSettings settings) => ColoredBox(
    color: Colors.black,
    child: SafeArea(
      child: ReaderViewport(
        cache: _viewModel.cache,
        mode: settings.mode,
        tapToTurn: settings.tapToTurn,
        doubleTapZoom: settings.doubleTapZoom,
        longPressZoom: settings.longPressZoom,
        pageIndex: _viewModel.index,
        pageOffset: _viewModel.pageOffset,
        onPositionChanged: _viewModel.reportPosition,
        onVisiblePagesChanged: (pages) => _visiblePages = pages,
        onPageChanged: _viewModel.seek,
        onToggleControls: _viewModel.toggleControls,
        switchingChapter: widget.switchingChapter,
        hasPreviousChapter: widget.hasPreviousChapter,
        hasNextChapter: widget.hasNextChapter,
        previousChapterTitle: widget.previousChapterTitle,
        nextChapterTitle: widget.nextChapterTitle,
        onPreviousChapter: widget.onPreviousChapter,
        onNextChapter: widget.onNextChapter,
        controls: _viewModel.controlsVisible
            ? _ReaderToolbar(
                title: widget.chapter.title,
                pageIndex: _viewModel.index,
                pageCount: widget.chapter.pageCount,
                mode: settings.mode,
                onOpenSettings: () => openReaderSettings(context),
                onImageActions: _imageBusy || widget.switchingChapter
                    ? null
                    : _imageActions,
                onSeek: _viewModel.seek,
                onPreviousChapter: widget.onPreviousChapter,
                onNextChapter: widget.onNextChapter,
                onChooseChapter: widget.onChooseChapter,
                switchingChapter: widget.switchingChapter,
              )
            : null,
      ),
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
    this.onImageActions,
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
  final VoidCallback? onImageActions;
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
                  IconButton(
                    tooltip: '图片操作',
                    onPressed: onImageActions,
                    icon: const Icon(Icons.image_outlined, color: Colors.white),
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
