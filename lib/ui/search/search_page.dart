import 'package:oho/app/providers.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/comics/comics.dart';
import '../../services/search/search.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import 'search_controller.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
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
        body: _SearchError(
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
              autofocus: true,
              clearable: true,
              enabled: catalog?.selected != null,
              onSubmit: (query) => _submit(catalog, query),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _SearchSources(catalog: catalog),
              if (catalog?.selected case final source?)
                for (final filter in source.filters)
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
                                selected:
                                    catalog!.filtersFor(
                                      source.id,
                                    )[filter.key] ==
                                    option.key,
                                onSelected: filter.enabled
                                    ? (_) => catalog.setFilter(
                                        filter.key,
                                        option.key,
                                      )
                                    : null,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              if (catalog?.error != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(catalog!.error!),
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
                      onPressed: catalog == null || catalog.history.isEmpty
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
              if (catalog == null || catalog.history.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('暂无搜索记录')),
                )
              else
                for (final query in catalog.history)
                  GestureDetector(
                    onLongPressStart: (details) =>
                        _historyMenu(catalog, query, details.globalPosition),
                    onSecondaryTapDown: (details) =>
                        _historyMenu(catalog, query, details.globalPosition),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const VerticalDivider(width: 1, thickness: 2),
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

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = searchControllerProvider(widget.initialQuery);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final catalog = ref.watch(searchCatalogProvider).value;
    final pagination = state.pagination;
    final page = pagination.current;
    return Scaffold(
      appBar: AppBar(
        title: _SearchInput(
          controller: _input,
          enabled: state.sourceId != null,
          onSubmit: (query) {
            FocusScope.of(context).unfocus();
            controller.search(query);
          },
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: state.sourceId == null || pagination.loading
                ? null
                : controller.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          ListenableBuilder(
            listenable: catalog ?? const AlwaysStoppedAnimation(0),
            builder: (_, _) => _SourceSelector(catalog: catalog),
          ),
          if (pagination.loading && page != null)
            const LinearProgressIndicator(),
          if (pagination.error != null)
            _SearchError(message: pagination.error!, onRetry: controller.retry),
          Expanded(
            child: state.sourceId == null
                ? const SizedBox.expand()
                : page == null
                ? pagination.loading
                      ? const Center(child: CircularProgressIndicator())
                      : const SizedBox.expand()
                : page.items.isEmpty
                ? const Center(child: Text('暂无搜索结果'))
                : ComicList(
                    key: ValueKey(
                      '${state.sourceId}/${state.query}/${pagination.index}/${pagination.generation}',
                    ),
                    entries: [
                      for (final comic in page.items)
                        ComicListEntry(
                          id: comic.id,
                          title: comic.title,
                          cover: _SearchCover(
                            key: ValueKey(
                              '${state.revision}/${comic.sourceId}/${comic.id}/${comic.coverUrl}',
                            ),
                            catalog: catalog!,
                            comic: comic,
                          ),
                          onOpen: () => openComicDetail(context, comic),
                          footer: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (comic.authors.isNotEmpty)
                                Text(
                                  comic.authors.join('、'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              if (comic.tags.isNotEmpty)
                                Text(
                                  comic.tags.join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          if (page != null)
            SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton(
                    onPressed: pagination.loading || pagination.index == 0
                        ? null
                        : controller.previous,
                    child: const Text('上一页'),
                  ),
                  Text(
                    '第${pagination.index + 1}${page.totalPages == null ? '' : '/${page.totalPages}'}页',
                  ),
                  TextButton(
                    onPressed: pagination.canNext ? controller.next : null,
                    child: const Text('下一页'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SearchInput extends StatelessWidget {
  const _SearchInput({
    required this.controller,
    required this.enabled,
    required this.onSubmit,
    this.autofocus = false,
    this.clearable = false,
  });
  final TextEditingController controller;
  final bool enabled;
  final bool autofocus;
  final bool clearable;
  final ValueChanged<String> onSubmit;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    enabled: enabled,
    textInputAction: TextInputAction.search,
    onSubmitted: onSubmit,
    decoration: InputDecoration(
      hintText: '搜索漫画',
      border: InputBorder.none,
      suffixIcon: IconButton(
        tooltip: clearable ? '清空输入' : '搜索',
        onPressed: !enabled
            ? null
            : clearable
            ? controller.clear
            : () => onSubmit(controller.text),
        icon: Icon(clearable ? Icons.close : Icons.search),
      ),
    ),
  );
}

class _SearchSources extends StatelessWidget {
  const _SearchSources({required this.catalog});
  final SearchService? catalog;

  @override
  Widget build(BuildContext context) {
    final entries = catalog?.entries ?? [];
    if (entries.isEmpty) return const Text('暂无可搜索的漫画源');
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in entries)
          _SearchChoice(
            label: entry.name,
            selected: catalog!.selected?.id == entry.id,
            onSelected: (_) => catalog!.select(entry.id),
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

class _SourceSelector extends StatelessWidget {
  const _SourceSelector({required this.catalog});
  final SearchService? catalog;

  @override
  Widget build(BuildContext context) {
    final entries = catalog?.entries ?? [];
    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('暂无可搜索的漫画源'),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: catalog!.selected?.id,
          hint: const Text('选择漫画源'),
          items: [
            for (final entry in entries)
              DropdownMenuItem(value: entry.id, child: Text(entry.name)),
          ],
          onChanged: (id) {
            if (id != null) catalog!.select(id);
          },
        ),
      ),
    );
  }
}

class _SearchError extends StatelessWidget {
  const _SearchError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        TextButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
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
