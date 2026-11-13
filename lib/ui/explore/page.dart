import 'package:oho/ui/core/comics/list/list.dart';
import 'package:oho/ui/core/app_floating_action_button.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/data/repositories/preferences/search_filters.dart';
import 'package:oho/ui/comic_detail/page.dart';
import 'package:oho/ui/explore/view_model.dart';
import 'package:oho/ui/explore/home.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/filters.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/pagination.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/comics/filter_dialog.dart';

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  bool _showRefresh = false;
  bool _filterEnabled = true;
  int _homeRefreshRevision = 0;

  bool _onScroll(UserScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        notification.direction == ScrollDirection.idle) {
      return false;
    }
    final show = notification.direction == ScrollDirection.forward;
    _setRefreshVisible(show);
    return false;
  }

  void _setRefreshVisible(bool show) {
    if (show != _showRefresh) setState(() => _showRefresh = show);
  }

  @override
  Widget build(BuildContext context) => ComicFilterBuilder(builder: _buildPage);

  Widget _buildPage(BuildContext context, SearchFilterPreferences settings) {
    bool hides(ComicSummary comic) => settings.hides(
      comic,
      display: ref
          .read(sourceCatalogProvider)
          ?.registry
          .display(comic.sourceId),
    );
    final catalog = ref.watch(exploreCatalogProvider).unwrapPrevious();
    final view = ref.watch(exploreViewModelProvider);
    final controller = ref.read(exploreViewModelProvider.notifier);
    controller.setActive(
      TickerMode.valuesOf(context).enabled &&
          (ModalRoute.isCurrentOf(context) ?? true),
    );
    final tab = view.selected;
    final entry = view.entries
        .where((e) => e.key == view.selectedKey)
        .firstOrNull;
    final hasHome = entry?.hasHome == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('探索'),
        actions: [
          if (entry != null)
            IconButton(
              tooltip: '筛选与排序',
              icon: const Icon(Icons.tune),
              onPressed: tab?.loading == true
                  ? null
                  : () async {
                      final key = view.selectedKey;
                      final values = await showSourceFilters(
                        context,
                        groups: hasHome ? const [] : view.groups,
                        values: hasHome ? const {} : view.filters,
                        filterEnabled: _filterEnabled,
                        matchCount: hasHome
                            ? (catalog.value?.cachedHome(entry) ?? [])
                                  .expand((section) => section.comics)
                                  .where(hides)
                                  .length
                            : tab?.current?.items.where(hides).length ?? 0,
                      );
                      if (mounted &&
                          values != null &&
                          ref.read(exploreViewModelProvider).selectedKey ==
                              key) {
                        setState(() => _filterEnabled = values.filterEnabled);
                        if (!hasHome &&
                            !mapEquals(values.values, view.filters)) {
                          controller.setFilters(values.values);
                        }
                      }
                    },
            ),
          MainPageActions(onOpenSettings: widget.onOpenSettings),
        ],
        bottom: view.entries.isEmpty
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: SizedBox(
                  height: 48,
                  child: DefaultTabController(
                    key: ValueKey(
                      Object.hashAll([
                        ...view.entries.map((entry) => entry.key),
                        view.selectedKey,
                      ]),
                    ),
                    length: view.entries.length,
                    initialIndex: view.entries.indexWhere(
                      (entry) => entry.key == view.selectedKey,
                    ),
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      onTap: (index) =>
                          controller.select(view.entries[index].key),
                      tabs: [
                        for (final entry in view.entries)
                          Tab(text: entry.label),
                      ],
                    ),
                  ),
                ),
              ),
      ),
      floatingActionButton: _showRefresh && view.selectedKey != null
          ? AppFloatingActionButton(
              heroTag: 'explore-refresh',
              tooltip: '刷新',
              icon: Icons.refresh,
              onPressed: hasHome
                  ? () => setState(() => _homeRefreshRevision++)
                  : tab?.loading == true
                  ? null
                  : controller.refresh,
            )
          : null,
      bottomNavigationBar:
          !hasHome && catalog.hasValue && view.entries.isNotEmpty && tab != null
          ? ComicPaginationBar(
              key: ValueKey(view.selectedKey),
              state: tab,
              onPrevious: controller.previous,
              onNext: controller.next,
              onJump: controller.jumpTo,
              onSeek: controller.seek,
            )
          : null,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (details) {
          final delta = details.primaryDelta ?? 0;
          if (delta != 0) _setRefreshVisible(delta > 0);
        },
        child: NotificationListener<UserScrollNotification>(
          onNotification: _onScroll,
          child: catalog.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => PageError(
              message: '$error',
              onRetry: () => ref.invalidate(exploreCatalogProvider),
            ),
            data: (catalog) {
              if (view.entries.isEmpty) {
                return const SizedBox.expand();
              }
              if (hasHome && catalog != null) {
                return ExploreHome(
                  key: ValueKey('${entry!.key}/${entry.revision}'),
                  catalog: catalog,
                  entry: entry,
                  refreshRevision: _homeRefreshRevision,
                  hides: (comic) => _filterEnabled && hides(comic),
                );
              }
              final page = tab?.current;
              if (tab == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return LoadingOverlay(
                loading: tab.loading,
                error: tab.error,
                onRetry: controller.retry,
                child: Column(
                  children: [
                    Expanded(
                      child: page == null
                          ? const SizedBox.expand()
                          : page.items.isEmpty
                          ? const SizedBox.expand()
                          : ComicList(
                              key: PageStorageKey(
                                '${view.selectedKey}/${tab.index}/${tab.generation}',
                              ),
                              entries: [
                                for (final comic in page.items)
                                  if (!_filterEnabled || !hides(comic))
                                    ComicListEntry(
                                      id: comic.id,
                                      identity: comic.identity,
                                      title: comic.title,
                                      summary: comic,
                                      cover: ComicThumbnail(
                                        content: ref.watch(comicsProvider),
                                        summary: comic,
                                      ),
                                      onOpen: () =>
                                          openComicDetail(context, comic),
                                      scene: ComicListScene.source,
                                    ),
                              ],
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
