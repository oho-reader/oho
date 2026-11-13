import 'package:oho/ui/core/comics/comic_list.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/preferences/search_filter_preferences.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/search/search_view_model.dart';
import 'package:oho/ui/search/search_suggestions.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_pagination_bar.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/search/search_input.dart';

class SearchResultsPage extends ConsumerStatefulWidget {
  const SearchResultsPage({super.key, required this.initialQuery});
  final String initialQuery;

  @override
  ConsumerState<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends ConsumerState<SearchResultsPage> {
  late final _input = TextEditingController(text: widget.initialQuery);
  final _focusNode = FocusNode();
  bool _filterEnabled = true;

  @override
  void dispose() {
    _input.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref
        .watch(searchFilterPreferencesProvider)
        .unwrapPrevious();
    return settings.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: PageError(
          message: '读取搜索设置失败：$error',
          onRetry: () => ref.invalidate(searchFilterPreferencesProvider),
        ),
      ),
      data: (settings) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) => _buildResults(context, settings),
      ),
    );
  }

  Widget _buildResults(BuildContext context, SearchFilterPreferences settings) {
    bool hides(ComicSummary comic) => settings.hides(
      comic,
      display: ref
          .read(sourceRepositoryProvider)
          ?.registry
          .display(comic.sourceId),
    );
    final provider = searchViewModelProvider(widget.initialQuery);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final annotations = ref.watch(comicAnnotationsProvider);
    final display = ref.watch(comicDisplayProvider);
    final catalog = ref.watch(searchRepositoryProvider).unwrapPrevious().value;
    final pagination = state.pagination;
    final page = pagination.current;
    final items =
        page?.items
            .where((comic) => !_filterEnabled || !hides(comic))
            .toList() ??
        <ComicSummary>[];
    final matchCount = page?.items.where(hides).length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: SearchInput(
          controller: _input,
          focusNode: _focusNode,
          clearable: true,
          enabled:
              state.sourceId != null ||
              (ref.read(sourceRegistryProvider)?.inputResolvers.isNotEmpty ??
                  false),
          onSubmit: (query) {
            FocusScope.of(context).unfocus();
            controller.search(query);
          },
        ),
        actions: [
          IconButton(
            tooltip: '搜索选项',
            icon: const Icon(Icons.tune),
            onPressed: catalog == null || catalog.entries.isEmpty
                ? null
                : () async {
                    FocusScope.of(context).unfocus();
                    final selection = await showDialog<SearchSelection>(
                      context: context,
                      builder: (_) => SearchConditionsDialog(
                        catalog: catalog,
                        filterEnabled: _filterEnabled,
                        matchCount: matchCount,
                        canSubmit: () => _input.text.trim().isNotEmpty,
                      ),
                    );
                    if (!mounted || selection == null) return;
                    final onlyFilterChanged =
                        selection.filterEnabled != _filterEnabled &&
                        _input.text.trim() == state.query &&
                        selection.sourceId == state.sourceId &&
                        mapEquals(
                          selection.filters,
                          catalog.filtersFor(selection.sourceId),
                        );
                    setState(() => _filterEnabled = selection.filterEnabled);
                    if (onlyFilterChanged) return;
                    controller.search(
                      _input.text,
                      sourceId: selection.sourceId,
                      filters: selection.filters,
                    );
                  },
          ),
        ],
      ),
      body: SearchSuggestions(
        sourceId: catalog?.selected?.id,
        input: _input,
        focusNode: _focusNode,
        bottomNavigationBar: ComicPaginationBar(
          state: pagination,
          onPrevious: controller.previous,
          onNext: controller.next,
          onJump: controller.jumpTo,
          onSeek: controller.seek,
        ),
        child: LoadingOverlay(
          loading: pagination.loading,
          error: pagination.error,
          onRetry: controller.retry,
          child: pagination.loading
              ? const SizedBox.expand()
              : Column(
                  children: [
                    Expanded(
                      child: state.sourceId == null
                          ? const SizedBox.expand()
                          : page == null
                          ? const SizedBox.expand()
                          : page.items.isEmpty
                          ? const SizedBox.expand()
                          : ComicList(
                              key: ValueKey(
                                '${state.sourceId}/${state.query}/${pagination.index}/${pagination.generation}',
                              ),
                              entries: display.prepare(
                                annotations.decorate([
                                  for (final comic in items)
                                    ComicListEntry(
                                      id: comic.id,
                                      identity: comic.identity,
                                      title: comic.title,
                                      summary: comic,
                                      cover: _SearchCover(
                                        key: ValueKey(
                                          '${state.revision}/${comic.sourceId}/${comic.id}/${comic.coverUrl}',
                                        ),
                                        catalog: catalog!,
                                        comic: comic,
                                      ),
                                      onOpen: () =>
                                          openComicDetail(context, comic),
                                      scene: ComicListScene.source,
                                    ),
                                ]),
                              ),
                            ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _SearchCover extends StatefulWidget {
  const _SearchCover({super.key, required this.catalog, required this.comic});
  final SearchRepository catalog;
  final ComicSummary comic;

  @override
  State<_SearchCover> createState() => _SearchCoverState();
}

class _SearchCoverState extends State<_SearchCover> {
  late final Future<Uint8List>? _bytes = widget.comic.coverUrl == null
      ? null
      : widget.catalog.readCover(widget.comic);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
