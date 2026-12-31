import 'dart:async';

import 'package:oho/ui/search/search_view_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/source_filter_groups.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/search/search_suggestions.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/search/search_input.dart';
import 'package:oho/ui/search/search_results_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery = ''});
  final String initialQuery;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _input = TextEditingController(text: widget.initialQuery);
  final _focusNode = FocusNode();
  final _dynamicGroups = <String, List<SearchFilter>>{};
  final _dynamicValues = <String, Map<String, Object?>>{};
  final _loadingFilterKeys = <String>{};

  @override
  void dispose() {
    _input.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _sourceKey(SearchSource source) => '${source.id}@${source.revision}';

  void _ensureDynamicFilters(dynamic catalog, SearchSource? selected) {
    if (catalog == null || selected == null || !selected.dynamicFilters) return;
    final key = _sourceKey(selected);
    if (_dynamicGroups.containsKey(key) || !_loadingFilterKeys.add(key)) return;
    unawaited(() async {
      try {
        final groups =
            await catalog.loadFilters(selected.id) as List<SearchFilter>;
        if (!mounted) return;
        setState(() {
          _dynamicGroups[key] = groups;
          _dynamicValues.putIfAbsent(
            key,
            () => Map<String, Object?>.of(sourceFilterValues(groups, const {})),
          );
        });
      } catch (_) {
        // Fall back to static filter declarations when dynamic loading fails.
      } finally {
        _loadingFilterKeys.remove(key);
      }
    }());
  }

  void _submit(String input) {
    final query = ref.read(searchEntryViewModelProvider).prepareSearch(input);
    if (query == null) return;
    final catalog = ref.read(searchRepositoryProvider).unwrapPrevious().value;
    final selected = catalog?.selected;
    final key = selected == null ? null : _sourceKey(selected);
    final initialGroups =
        selected != null && selected.dynamicFilters && key != null
        ? _dynamicGroups[key]
        : null;
    final initialFilters =
        selected != null &&
            selected.dynamicFilters &&
            key != null &&
            _dynamicValues.containsKey(key)
        ? Map<String, Object?>.of(_dynamicValues[key]!)
        : null;
    _input.text = query;
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchResultsPage(
          initialQuery: query,
          initialFilters: initialFilters,
          initialFilterGroups: initialGroups,
        ),
      ),
    );
  }

  Future<void> _historyMenu(String query, Offset position) async {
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
        PopupMenuItem(value: 'delete', child: DestructiveMenuLabel('删除')),
      ],
    );
    if (!mounted) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: query));
    } else if (action == 'delete') {
      ref.read(searchEntryViewModelProvider).removeHistory(query);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(searchRepositoryProvider).unwrapPrevious();
    return catalog.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('搜索')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('搜索')),
        body: PageError(
          message: '$error',
          onRetry: () => ref.invalidate(searchRepositoryProvider),
        ),
      ),
      data: (catalog) => ListenableBuilder(
        listenable: catalog ?? const AlwaysStoppedAnimation(0),
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: SearchInput(
              controller: _input,
              focusNode: _focusNode,
              autofocus: true,
              clearable: true,
              enabled:
                  catalog?.selected != null ||
                  (ref
                          .read(sourceRegistryProvider)
                          ?.inputResolvers
                          .isNotEmpty ??
                      false),
              onSubmit: (query) => _submit(query),
            ),
          ),
          body: SearchSuggestions(
            sourceId: catalog?.selected?.id,
            input: _input,
            focusNode: _focusNode,
            child: catalog?.error != null
                ? PageError(
                    message: catalog!.error!,
                    onRetry: () => ref.invalidate(searchRepositoryProvider),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        '漫画源',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      SearchSources(
                        entries: catalog?.entries ?? const [],
                        selectedId: catalog?.selected?.id,
                        onSelected: (id) =>
                            ref.read(searchEntryViewModelProvider).select(id),
                      ),
                      SourceFilterGroups(
                        groups: () {
                          final selected = catalog?.selected;
                          _ensureDynamicFilters(catalog, selected);
                          if (selected == null) return const <SearchFilter>[];
                          if (selected.dynamicFilters) {
                            return _dynamicGroups[_sourceKey(selected)] ??
                                selected.filters;
                          }
                          return selected.filters;
                        }(),
                        values: () {
                          final selected = catalog?.selected;
                          if (selected == null) {
                            return const <String, Object?>{};
                          }
                          if (selected.dynamicFilters) {
                            final key = _sourceKey(selected);
                            final groups =
                                _dynamicGroups[key] ?? selected.filters;
                            return _dynamicValues[key] ??
                                sourceFilterValues(groups, const {});
                          }
                          return catalog!.filtersFor(selected.id);
                        }(),
                        groupPadding: const EdgeInsets.only(top: 16),
                        onChanged: (key, value) {
                          final selected = catalog?.selected;
                          if (selected != null && selected.dynamicFilters) {
                            final sourceKey = _sourceKey(selected);
                            final groups =
                                _dynamicGroups[sourceKey] ?? selected.filters;
                            setState(() {
                              final current = _dynamicValues.putIfAbsent(
                                sourceKey,
                                () => Map<String, Object?>.of(
                                  sourceFilterValues(groups, const {}),
                                ),
                              );
                              current[key] = value;
                            });
                            return;
                          }
                          ref
                              .read(searchEntryViewModelProvider)
                              .setFilter(key, value);
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Row(
                          children: [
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
                                      final clear =
                                          await showConfirmationDialog(
                                            context,
                                            title: '清空搜索历史？',
                                            confirmLabel: '清空',
                                          );
                                      if (clear == true && mounted) {
                                        ref
                                            .read(searchEntryViewModelProvider)
                                            .clearHistory();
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
                            onLongPressStart: (details) =>
                                _historyMenu(query, details.globalPosition),
                            onSecondaryTapDown: (details) =>
                                _historyMenu(query, details.globalPosition),
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                query,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: catalog.selected == null
                                  ? null
                                  : () => _submit(query),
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
