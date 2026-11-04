import 'package:oho/app/providers.dart';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../shared/loading_overlay.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/comics/comics.dart';
import '../../models/search/search_settings.dart';
import '../../models/sources/sources.dart' show SearchSource;
import '../../services/search/search.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_filter.dart';
import '../shared/comic_list.dart';
import '../shared/library_metadata.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/page_error.dart';
import 'search_controller.dart';
import 'search_settings_page.dart';
import 'search_suggestions.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery = ''});
  final String initialQuery;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _input = TextEditingController(text: widget.initialQuery);
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _input.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit(SearchService? catalog, String query) {
    query = query.trim();
    if (query.isEmpty || catalog?.selected == null) return;
    _input.text = query;
    FocusScope.of(context).unfocus();
    catalog!.record(query);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchResultsPage(initialQuery: query),
      ),
    );
  }

  Future<void> _historyMenu(
    SearchService catalog,
    String query,
    Offset position,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final local = overlay.globalToLocal(position);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        local & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: 'copy', child: Text('复制')),
        PopupMenuItem(value: 'delete', child: Text('删除')),
      ],
    );
    if (!mounted) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: query));
    } else if (action == 'delete') {
      catalog.removeHistory(query);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(searchCatalogProvider);
    return catalog.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('搜索')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('搜索')),
        body: PageError(
          message: '$error',
          onRetry: () => ref.invalidate(searchCatalogProvider),
        ),
      ),
      data: (catalog) => ListenableBuilder(
        listenable: catalog ?? const AlwaysStoppedAnimation(0),
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: _SearchInput(
              controller: _input,
              focusNode: _focusNode,
              autofocus: true,
              clearable: true,
              enabled:
                  catalog?.selected != null ||
                  (ref.read(sourcesModelProvider)?.inputResolvers.isNotEmpty ??
                      false),
              onSubmit: (query) => _submit(catalog, query),
            ),
          ),
          body: SearchSuggestions(
            sourceId: catalog?.selected?.id,
            input: _input,
            focusNode: _focusNode,
            child: catalog?.error != null
                ? PageError(
                    message: catalog!.error!,
                    onRetry: () => ref.invalidate(searchCatalogProvider),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _SearchSources(
                        entries: catalog?.entries ?? const [],
                        selectedId: catalog?.selected?.id,
                        onSelected: (id) => catalog?.select(id),
                      ),
                      _SearchFilterGroups(
                        source: catalog?.selected,
                        values: catalog?.selected == null
                            ? const {}
                            : catalog!.filtersFor(catalog.selected!.id),
                        onChanged: (key, value) =>
                            catalog?.setFilter(key, value),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Row(
                          children: [
                            const Icon(Icons.history),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '搜索历史',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: '清空全部',
                              onPressed:
                                  catalog == null || catalog.history.isEmpty
                                  ? null
                                  : () async {
                                      final clear = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: const Text('清空搜索历史？'),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: const Text('取消'),
                                            ),
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              child: const Text('清空'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (clear == true && mounted) {
                                        catalog.clearHistory();
                                      }
                                    },
                              icon: const Icon(Icons.delete_sweep_outlined),
                            ),
                          ],
                        ),
                      ),
                      if (catalog != null)
                        for (final query in catalog.history)
                          GestureDetector(
                            onLongPressStart: (details) => _historyMenu(
                              catalog,
                              query,
                              details.globalPosition,
                            ),
                            onSecondaryTapDown: (details) => _historyMenu(
                              catalog,
                              query,
                              details.globalPosition,
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              leading: const VerticalDivider(
                                width: 1,
                                thickness: 2,
                              ),
                              title: Text(
                                query,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: catalog.selected == null
                                  ? null
                                  : () => _submit(catalog, query),
                            ),
                          ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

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
    final settings = ref.watch(searchSettingsModelProvider);
    return settings.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: PageError(
          message: '读取搜索设置失败：$error',
          onRetry: () => ref.invalidate(searchSettingsModelProvider),
        ),
      ),
      data: (settings) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) => _buildResults(context, settings),
      ),
    );
  }

  Widget _buildResults(BuildContext context, SearchSettingsModel settings) {
    final provider = searchControllerProvider(widget.initialQuery);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final catalog = ref.watch(searchCatalogProvider).value;
    final pagination = state.pagination;
    final page = pagination.current;
    final items =
        page?.items
            .where((comic) => !_filterEnabled || !settings.hides(comic))
            .toList() ??
        <ComicSummary>[];
    final matchCount = page?.items.where(settings.hides).length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: _SearchInput(
          controller: _input,
          focusNode: _focusNode,
          clearable: true,
          enabled:
              state.sourceId != null ||
              (ref.read(sourcesModelProvider)?.inputResolvers.isNotEmpty ??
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
                    final selection = await showDialog<_SearchSelection>(
                      context: context,
                      builder: (_) => _SearchConditionsDialog(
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
                          : LibraryComicList(
                              key: ValueKey(
                                '${state.sourceId}/${state.query}/${pagination.index}/${pagination.generation}',
                              ),
                              entries: [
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
                                    useSourceMetadata: true,
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _SearchInput extends StatelessWidget {
  const _SearchInput({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSubmit,
    this.autofocus = false,
    this.clearable = false,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool autofocus;
  final bool clearable;
  final ValueChanged<String> onSubmit;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: focusNode,
    builder: (context, _) => TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      enabled: enabled,
      textInputAction: TextInputAction.search,
      onSubmitted: onSubmit,
      decoration: InputDecoration(
        hintText: '搜索漫画',
        border: InputBorder.none,
        suffixIcon: Visibility(
          visible: !clearable || focusNode.hasFocus,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: IconButton(
            tooltip: clearable ? '清空输入' : '搜索',
            onPressed: !enabled
                ? null
                : clearable
                ? controller.clear
                : () => onSubmit(controller.text),
            icon: Icon(clearable ? Icons.close : Icons.search),
          ),
        ),
      ),
    ),
  );
}

class _SearchSources extends StatelessWidget {
  const _SearchSources({
    required this.entries,
    required this.selectedId,
    required this.onSelected,
  });
  final List<SearchSource> entries;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in entries)
          _SearchChoice(
            label: entry.name,
            selected: selectedId == entry.id,
            onSelected: (_) => onSelected(entry.id),
          ),
      ],
    );
  }
}

class _SearchChoice extends StatelessWidget {
  const _SearchChoice({
    required this.label,
    required this.selected,
    required this.onSelected,
  });
  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: onSelected,
      showCheckmark: false,
      selectedColor: colors.primary,
      backgroundColor: colors.surface,
      labelStyle: Theme.of(context).textTheme.bodyLarge
          ?.copyWith(color: selected ? colors.onPrimary : colors.onSurface),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      side: BorderSide(color: selected ? colors.primary : colors.outline),
    );
  }
}

class _SearchFilterGroups extends StatelessWidget {
  const _SearchFilterGroups({
    required this.source,
    required this.values,
    required this.onChanged,
  });
  final SearchSource? source;
  final Map<String, Object?> values;
  final void Function(String key, Object? value) onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final filter in source?.filters ?? [])
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                filter.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in filter.options.entries)
                    _SearchChoice(
                      label: option.value,
                      selected: filter.multiple
                          ? (values[filter.key] as List? ?? []).contains(
                              option.key,
                            )
                          : values[filter.key] == option.key,
                      onSelected: filter.enabled
                          ? (_) {
                              if (filter.multiple) {
                                final selected = List<String>.from(
                                  values[filter.key] as List? ?? [],
                                );
                                selected.contains(option.key)
                                    ? selected.remove(option.key)
                                    : selected.add(option.key);
                                onChanged(filter.key, selected);
                              } else {
                                onChanged(filter.key, option.key);
                              }
                            }
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

class _SearchSelection {
  const _SearchSelection(this.sourceId, this.filters, this.filterEnabled);
  final String sourceId;
  final Map<String, Object?> filters;
  final bool filterEnabled;
}

class _SearchConditionsDialog extends StatefulWidget {
  const _SearchConditionsDialog({
    required this.catalog,
    required this.canSubmit,
    required this.filterEnabled,
    required this.matchCount,
  });
  final SearchService catalog;
  final bool Function() canSubmit;
  final bool filterEnabled;
  final int matchCount;

  @override
  State<_SearchConditionsDialog> createState() =>
      _SearchConditionsDialogState();
}

class _SearchConditionsDialogState extends State<_SearchConditionsDialog> {
  late String? _sourceId = widget.catalog.selected?.id;
  late bool _filterEnabled = widget.filterEnabled;
  final _drafts = <String, Map<String, Object?>>{};
  String? _error;

  Map<String, Object?> _values(String sourceId) => _drafts.putIfAbsent(
    sourceId,
    () => {
      for (final value in widget.catalog.filtersFor(sourceId).entries)
        value.key: value.value,
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.catalog,
    builder: (context, _) {
      final entries = widget.catalog.entries;
      final source = entries
          .where((entry) => entry.id == _sourceId)
          .firstOrNull;
      return Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '搜索选项',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: '搜索设置',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SearchSettingsPage(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '搜索于',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        _SearchSources(
                          entries: entries,
                          selectedId: source?.id,
                          onSelected: (id) => setState(() {
                            _sourceId = id;
                            _error = null;
                          }),
                        ),
                        _SearchFilterGroups(
                          source: source,
                          values: source == null
                              ? const {}
                              : _values(source.id),
                          onChanged: (key, value) =>
                              setState(() => _values(source!.id)[key] = value),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ComicFilterOptions(
                  enabled: _filterEnabled,
                  matchCount: widget.matchCount,
                  onChanged: (value) => setState(() => _filterEnabled = value),
                ),
                const SizedBox(height: 8),
                Center(
                  child: FilledButton(
                    onPressed: source == null
                        ? null
                        : () {
                            if (!widget.canSubmit()) {
                              setState(() => _error = '请输入搜索关键词');
                              return;
                            }
                            Navigator.pop(
                              context,
                              _SearchSelection(
                                source.id,
                                Map.of(_values(source.id)),
                                _filterEnabled,
                              ),
                            );
                          },
                    child: const Text('确认'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SearchCover extends StatefulWidget {
  const _SearchCover({super.key, required this.catalog, required this.comic});
  final SearchService catalog;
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
