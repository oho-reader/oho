import 'package:oho/app/providers.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/search/search_settings.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_filter.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/library_metadata.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/main_page_actions.dart';
import '../shared/retry_message.dart';
import '../shared/loading_overlay.dart';
import 'explore_controller.dart';
import 'explore_home.dart';
import '../shared/source_filter_sheet.dart';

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

  Widget _buildPage(BuildContext context, SearchSettingsModel settings) {
    final catalog = ref.watch(exploreCatalogProvider);
    final view = ref.watch(exploreControllerProvider);
    final controller = ref.read(exploreControllerProvider.notifier);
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
                                  .where(settings.hides)
                                  .length
                            : tab?.current?.items
                                      .where(settings.hides)
                                      .length ??
                                  0,
                      );
                      if (mounted &&
                          values != null &&
                          ref.read(exploreControllerProvider).selectedKey ==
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
          ? FloatingActionButton(
              tooltip: '刷新',
              onPressed: hasHome
                  ? () => setState(() => _homeRefreshRevision++)
                  : tab?.loading == true
                  ? null
                  : controller.refresh,
              child: const Icon(Icons.refresh),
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
            error: (error, _) => RetryMessage(
              message: '$error',
              onRetry: () => ref.invalidate(exploreCatalogProvider),
            ),
            data: (catalog) {
              if (view.entries.isEmpty) {
                return const Center(child: Text('暂无已启用的漫画源'));
              }
              if (hasHome && catalog != null) {
                return ExploreHome(
                  key: ValueKey('${entry!.key}/${entry.revision}'),
                  catalog: catalog,
                  entry: entry,
                  refreshRevision: _homeRefreshRevision,
                  hides: (comic) => _filterEnabled && settings.hides(comic),
                );
              }
              final page = tab?.current;
              if (tab == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return LoadingOverlay(
                loading: tab.loading && tab.current == null,
                child: Column(
                  children: [
                    if (tab.error != null)
                      RetryMessage(
                        message: tab.error!,
                        onRetry: controller.retry,
                      ),
                    Expanded(
                      child: page == null
                          ? const SizedBox.expand()
                          : page.items.isEmpty
                          ? const Center(child: Text('暂无漫画'))
                          : LibraryComicList(
                              key: PageStorageKey(
                                '${view.selectedKey}/${tab.index}/${tab.generation}',
                              ),
                              entries: [
                                for (final comic in page.items)
                                  if (!_filterEnabled || !settings.hides(comic))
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
                                      useSourceMetadata: true,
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
