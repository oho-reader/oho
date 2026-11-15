import 'dart:async';

import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/explore/explore_home_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/explore_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/categories/category_list_page.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/comics/source_comic_sliver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';

class ExploreHome extends ConsumerStatefulWidget {
  const ExploreHome({
    super.key,
    required this.catalog,
    required this.entry,
    required this.hides,
    this.refreshRevision = 0,
  });
  final ExploreRepository catalog;
  final SourceExplore entry;
  final int refreshRevision;
  final bool Function(ComicSummary comic) hides;
  @override
  ConsumerState<ExploreHome> createState() => _ExploreHomeState();
}

class _ExploreHomeState extends ConsumerState<ExploreHome> {
  late ExploreHomeViewModel _viewModel;

  void _createViewModel() {
    _viewModel = ExploreHomeViewModel(
      widget.catalog,
      widget.entry,
      log: ref.read(appLogProvider),
    );
    unawaited(_viewModel.refreshIfStale());
  }

  @override
  void initState() {
    super.initState();
    _createViewModel();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      unawaited(_viewModel.refreshIfStale());
    }
  }

  @override
  void didUpdateWidget(ExploreHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.catalog != oldWidget.catalog ||
        widget.entry.key != oldWidget.entry.key ||
        widget.entry.revision != oldWidget.entry.revision) {
      _viewModel.dispose();
      _createViewModel();
    }
    if (widget.refreshRevision != oldWidget.refreshRevision) {
      unawaited(_viewModel.refresh());
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _more(ExploreSection section) {
    final entry = widget.entry;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryListPage(
          entry: CategoryEntry(
            CategorySource(entry.sourceId, entry.manifest.name, entry.revision),
            section.title,
            section.more!,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _viewModel,
    builder: (context, _) => LoadingOverlay(
      loading: _viewModel.loading,
      error: _viewModel.error == null ? null : '推荐加载失败：${_viewModel.error}',
      onRetry: _viewModel.refresh,
      child: CustomScrollView(
        key: PageStorageKey(
          'explore-home/${widget.entry.key}/${widget.entry.revision}',
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          for (final section in _viewModel.sections ?? <ExploreSection>[]) ...[
            SliverToBoxAdapter(
              child: ListTile(
                title: Text(
                  section.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                trailing: section.more == null
                    ? null
                    : TextButton(
                        onPressed: () => _more(section),
                        child: const Text('更多'),
                      ),
              ),
            ),
            SourceComicSliver(
              entries: ref
                  .watch(comicDisplayProvider)
                  .prepare(
                    ref.watch(comicAnnotationsProvider).decorate([
                      for (final comic in section.comics)
                        if (!widget.hides(comic))
                          ComicListEntry(
                            id: comic.identity.key,
                            identity: comic.identity,
                            title: comic.title,
                            summary: comic,
                            cover: ComicThumbnail(
                              content: ref.watch(comicRepositoryProvider),
                              summary: comic,
                            ),
                            onOpen: () => openComicDetail(context, comic),
                            scene: ComicListScene.source,
                          ),
                    ]),
                  ),
            ),
          ],
        ],
      ),
    ),
  );
}
