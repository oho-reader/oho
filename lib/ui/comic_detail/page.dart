import 'package:oho/ui/comic_detail/header.dart';
import 'package:oho/ui/favorites/providers.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/core/comics/downloaded_chapter_icon.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/comic_detail/view_model.dart';
import 'package:oho/ui/comic_detail/comments.dart';
import 'package:oho/ui/comic_detail/cover.dart';
import 'package:oho/ui/comic_detail/thumbnail_tile.dart';
import 'package:oho/ui/comic_detail/thumbnail_feedback.dart';
import 'package:oho/ui/downloads/chapters.dart';
import 'package:oho/ui/favorites/editing.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/comics/source_list.dart';
import 'package:oho/ui/core/app_floating_action_button.dart';

Future<void> openComicDetail(BuildContext context, ComicSummary summary) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ComicDetailPage(summary: summary)),
    );

class ComicDetailPage extends ConsumerStatefulWidget {
  const ComicDetailPage({super.key, required this.summary});
  final ComicSummary summary;

  @override
  ConsumerState<ComicDetailPage> createState() => _ComicDetailPageState();
}

class _ComicDetailPageState extends ConsumerState<ComicDetailPage> {
  final _scroll = ScrollController();
  bool _editingFavorite = false;
  bool _editingReadLater = false;
  bool _scrolled = false;

  ComicDetailViewModel get _controller =>
      ref.read(comicDetailViewModelProvider(widget.summary));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final scrolled = _scroll.offset > 180;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open({
    String? chapterId,
    int? pageIndex,
    bool fromBeginning = false,
  }) async {
    final controller = _controller;
    try {
      final catalog = controller.catalog;
      final directory = controller.directory;
      if (fromBeginning) {
        chapterId = await directory.first();
        pageIndex = 0;
        if (!mounted) return;
      }
      final history = ref.read(historyProvider);
      await ReadingNavigation(
        history: history,
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: controller.identity,
        summary: controller.details.summary,
        explicitChapterId: controller.isGallery
            ? (pageIndex == null ? null : ComicRepository.galleryUnitId)
            : chapterId,
        explicitPageIndex: pageIndex,
        resumePolicy: controller.details.offline
            ? ReadingResumePolicy.firstAvailableChapter
            : ReadingResumePolicy.requireSavedChapter,
        loadChapter: (id) => catalog.chapter(controller.identity, id),
        adjacentChapter: directory.adjacent,
        chapterDirectory: directory,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    }
  }

  Future<void> _refreshInformation() async {
    if (_controller.busy) return;
    try {
      await _controller.refreshInformation();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('信息已刷新')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('刷新失败：$error')));
      }
    }
  }

  Future<void> _download() async {
    final controller = _controller;
    if (!controller.isGallery) {
      await openChapterDownloadPage(
        context,
        comic: controller.details.summary,
        directory: controller.catalog.directory(controller.identity),
        downloads: ref.read(downloadsProvider)!,
        cover: controller.catalog.cachedThumbnail(controller.details.summary),
      );
      return;
    }
    try {
      await controller.downloadGallery();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已加入下载队列')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('下载失败：$error')));
      }
    }
  }

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已复制')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('复制失败：$error')));
      }
    }
  }

  Future<void> _favorite(bool isFavorite) async {
    final store = ref.read(favoritesProvider);
    if (store == null || _editingFavorite) return;
    setState(() => _editingFavorite = true);
    try {
      final controller = _controller;
      final item = FavoriteItem(
        controller.identity,
        controller.details.summary.title,
        summary: controller.details.summary,
      );
      final sources = ref.read(sourceCatalogProvider);
      if (isFavorite) {
        await openEditFavoriteLists(context, store, item, sources: sources);
      } else {
        await openAddToFavorites(context, store, [item], sources: sources);
      }
      if (mounted) {
        ref.invalidate(networkFavoriteFoldersProvider);
        ref.invalidate(networkFavoriteComicsProvider);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('收藏操作失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _editingFavorite = false);
    }
  }

  Future<void> _toggleReadLater(bool included) async {
    final store = ref.read(readLaterProvider);
    if (store == null || _editingReadLater) return;
    setState(() => _editingReadLater = true);
    try {
      await _controller.toggleReadLater(included);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('更新稍后再看失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _editingReadLater = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(comicDetailViewModelProvider(widget.summary));
    final favorites = ref.watch(favoritesSnapshotProvider);
    final history = ref.watch(historyEntriesProvider);
    final readLater = ref.watch(readLaterEntriesProvider);
    final queued =
        readLater.asData?.value.any(
          (comic) => comic.identity.key == controller.identity.key,
        ) ??
        false;
    final queueReady =
        ref.watch(readLaterProvider) != null &&
        !readLater.isLoading &&
        !readLater.hasError;
    final previous = history.asData?.value
        .where((entry) => entry.identity.key == controller.identity.key)
        .firstOrNull;
    final isFavorite =
        favorites.asData?.value.contains(controller.identity) ?? false;
    final store = ref.watch(favoritesProvider);
    final downloadedChapterIds = ref.watch(
      downloadedChapterIdsProvider(controller.identity.key),
    );
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.ready ||
            favorites.isLoading ||
            history.isLoading ||
            readLater.isLoading) {
          final error = controller.detailError ?? controller.chapterError;
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : PageError(
                      message: controller.detailError != null
                          ? '信息加载失败：$error'
                          : '章节加载失败：$error',
                      onRetry: controller.refresh,
                    ),
            ),
          );
        }
        final pageError = controller.chapterError;
        final chapters = controller.isGallery
            ? <ChapterInfo>[]
            : controller.visibleChapters;
        final thumbs = controller.thumbnails;
        final showPreviews =
            thumbs != null ||
            controller.preparingThumbnails ||
            controller.thumbnailError != null;
        final chapterRows = (chapters.length + 1) ~/ 2;
        const thumbColumns = 2;
        final thumbRows =
            ((thumbs?.items.length ?? 0) + thumbColumns - 1) ~/ thumbColumns;
        return Scaffold(
          appBar: AppBar(
            title: _scrolled ? Text(controller.details.summary.title) : null,
            bottom: controller.refreshingInformation
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(4),
                    child: LinearProgressIndicator(),
                  )
                : null,
            actions: [
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: const Icon(Icons.more_horiz),
                onSelected: (action) {
                  if (action == 'refreshInformation') {
                    _refreshInformation();
                  } else {
                    _copy(
                      action == 'title'
                          ? controller.details.summary.title
                          : controller.details.summary.id,
                    );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'title', child: Text('复制标题')),
                  const PopupMenuItem(value: 'id', child: Text('复制ID')),
                  if (controller.identity.source != 'local')
                    PopupMenuItem(
                      value: 'refreshInformation',
                      enabled: !controller.busy,
                      child: const Text('刷新信息'),
                    ),
                ],
              ),
            ],
          ),
          floatingActionButton: _scrolled && pageError == null
              ? AppFloatingActionButton(
                  heroTag: 'comic-detail-top',
                  tooltip: '回到顶部',
                  icon: Icons.arrow_upward,
                  onPressed: () => _scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  ),
                )
              : null,
          body: LoadingOverlay(
            loading: false,
            error: pageError == null ? null : '章节加载失败：$pageError',
            onRetry: controller.loadChapters,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverList.builder(
                  itemCount:
                      chapterRows + 2 + (showPreviews ? thumbRows + 2 : 0),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ComicDetailHeader(
                        controller: controller,
                        previous: previous,
                        isFavorite: isFavorite,
                        queued: queued,
                        queueReady: queueReady,
                        favoritesReady:
                            store != null &&
                            !favorites.isLoading &&
                            !favorites.hasError,
                        canDownload:
                            ref.watch(downloadsProvider) != null &&
                            controller.details.summary.sourceId != 'local',
                        historyLoading: historyLoading,
                        editingReadLater: _editingReadLater,
                        editingFavorite: _editingFavorite,
                        informationKey: controller.details,
                        coverKey: (
                          controller.catalog,
                          controller.catalog.thumbnailKey(
                            controller.details.summary,
                          ),
                        ),
                        loadCover: () => controller.catalog.cover(
                          controller.details.summary,
                        ),
                        onCover: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => CoverImagePage(
                              load: () => controller.catalog.cover(
                                controller.details.summary,
                              ),
                            ),
                          ),
                        ),
                        onReadLater: () => _toggleReadLater(queued),
                        onFavorite: () => _favorite(isFavorite),
                        onComments: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) =>
                                CommentsPage(comic: controller.identity),
                          ),
                        ),
                        onDownload: _download,
                        onRead: () => _open(),
                        onReadFromBeginning: () => _open(fromBeginning: true),
                      );
                    }
                    if (index > chapterRows + 1) {
                      final row = index - chapterRows - 2;
                      if (row == 0) {
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            '预览',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        );
                      }
                      if (row > thumbRows) {
                        // Load at the thumbnail boundary, not after recommendations.
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              thumbs != null &&
                              identical(controller.thumbnails, thumbs) &&
                              thumbs.error == null) {
                            thumbs.loadNext();
                          }
                        });
                        if (thumbRows > 0 &&
                            controller.thumbnailError == null &&
                            !(thumbs?.loading ?? false)) {
                          return const SizedBox.shrink();
                        }
                        return ThumbnailFeedback(
                          error: controller.thumbnailError,
                          loading:
                              controller.preparingThumbnails ||
                              (thumbs?.loading ?? false),
                          onRetry: controller.retryThumbnails,
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(
                          children: [
                            for (
                              var column = 0;
                              column < thumbColumns;
                              column++
                            )
                              Expanded(
                                child:
                                    (row - 1) * thumbColumns + column >=
                                        thumbs!.items.length
                                    ? const SizedBox.shrink()
                                    : DetailThumbnailTile(
                                        key: ValueKey(
                                          '${identityHashCode(thumbs)}/${thumbs.items[(row - 1) * thumbColumns + column].id}',
                                        ),
                                        thumbnails: thumbs,
                                        item:
                                            thumbs.items[(row - 1) *
                                                    thumbColumns +
                                                column],
                                        onOpen: (item) => _open(
                                          chapterId: item.chapterId,
                                          pageIndex: item.pageIndex,
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      );
                    }
                    if (index == chapterRows + 1) {
                      if (controller.isGallery) return const SizedBox.shrink();
                      return Column(
                        children: [
                          if (controller.loadingChapters)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(),
                            ),
                          if (controller.canExpand || controller.expanded)
                            _expansionButton(
                              expanded: controller.expanded,
                              onPressed: controller.toggleExpanded,
                              label: controller.expanded
                                  ? '收起章节'
                                  : '显示全部 (${controller.groupChapterCount}${controller.directory.complete ? '' : '+'})',
                            ),
                        ],
                      );
                    }
                    final first = (index - 1) * 2;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _chapterButton(
                              chapters[first],
                              previous,
                              downloaded: downloadedChapterIds.contains(
                                chapters[first].id,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: first + 1 < chapters.length
                                ? _chapterButton(
                                    chapters[first + 1],
                                    previous,
                                    downloaded: downloadedChapterIds.contains(
                                      chapters[first + 1].id,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if (controller.details.related.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      child: Text(
                        '相关推荐',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  SourceComicSliver(
                    onOpen: (comic) => openComicDetail(context, comic),
                    comics: controller.details.related,
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _expansionButton({
    required bool expanded,
    required String label,
    required VoidCallback onPressed,
  }) => TextButton.icon(
    onPressed: onPressed,
    icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
    label: Text(label),
  );

  Widget _chapterButton(
    ChapterInfo chapter,
    HistoryEntry? previous, {
    required bool downloaded,
  }) {
    final colors = Theme.of(context).colorScheme;
    final selected = previous?.chapterId == chapter.id;
    return Tooltip(
      key: ValueKey(chapter.id),
      message: chapter.title,
      triggerMode: TooltipTriggerMode.longPress,
      showDuration: const Duration(seconds: 3),
      child: TextButton(
        onPressed: () => _open(chapterId: chapter.id),
        style: TextButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          backgroundColor: selected
              ? colors.primaryContainer
              : colors.surfaceContainer,
          foregroundColor: selected
              ? colors.onPrimaryContainer
              : colors.onSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (downloaded) ...[
              const DownloadedChapterIcon(),
              const SizedBox(width: 6),
            ],
            if (selected) ...[
              const Icon(Icons.history, size: 18),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                chapter.title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get historyLoading => ref.read(historyEntriesProvider).isLoading;
}
