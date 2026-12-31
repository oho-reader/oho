import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/domain/source.dart'
    show SearchFilter, SearchSource, sourceFilterValues;
import 'package:oho/ui/settings/search_settings_page.dart';
import 'package:oho/ui/core/justified_choices.dart';
import 'package:oho/ui/core/comics/comic_filters.dart';
import 'package:oho/ui/core/comics/source_filter_groups.dart';
import 'package:oho/ui/core/feedback/scrollable_dialog.dart';

class SearchInput extends StatelessWidget {
  const SearchInput({
    super.key,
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
      onTapOutside: (_) => focusNode.unfocus(),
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

class SearchSources extends StatelessWidget {
  const SearchSources({
    super.key,
    required this.entries,
    required this.selectedId,
    required this.onSelected,
  });
  final List<SearchSource> entries;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return JustifiedChoices(
      children: [
        for (final entry in entries)
          IntrinsicWidth(
            child: ChoiceChip(
              label: Center(child: Text(entry.name)),
              showCheckmark: false,
              selected: selectedId == entry.id,
              onSelected: (_) => onSelected(entry.id),
            ),
          ),
      ],
    );
  }
}

class SearchSelection {
  const SearchSelection(
    this.sourceId,
    this.filters,
    this.filterEnabled, {
    this.filterGroups,
  });
  final String sourceId;
  final Map<String, Object?> filters;
  final bool filterEnabled;
  final List<SearchFilter>? filterGroups;
}

class SearchConditionsDialog extends StatefulWidget {
  const SearchConditionsDialog({
    super.key,
    required this.catalog,
    required this.canSubmit,
    required this.filterEnabled,
    required this.matchCount,
    this.initialSourceId,
    this.initialFilters,
    this.initialFilterGroups,
  });
  final SearchRepository catalog;
  final bool Function() canSubmit;
  final bool filterEnabled;
  final int matchCount;
  final String? initialSourceId;
  final Map<String, Object?>? initialFilters;
  final List<SearchFilter>? initialFilterGroups;

  @override
  State<SearchConditionsDialog> createState() => SearchConditionsDialogState();
}

class SearchConditionsDialogState extends State<SearchConditionsDialog> {
  late String? _sourceId =
      widget.initialSourceId ?? widget.catalog.selected?.id;
  late bool _filterEnabled = widget.filterEnabled;
  final _drafts = <String, Map<String, Object?>>{};
  final _dynamicGroups = <String, List<SearchFilter>>{};
  final _loadingSources = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    final sourceId = _sourceId;
    if (sourceId != null) {
      if (widget.initialFilterGroups != null) {
        _dynamicGroups[sourceId] = widget.initialFilterGroups!;
      }
      if (widget.initialFilters != null) {
        _drafts[sourceId] = Map<String, Object?>.of(widget.initialFilters!);
      }
    }
  }

  List<SearchFilter> _groupsFor(SearchSource source) {
    if (source.dynamicFilters) {
      _ensureDynamicFilters(source);
      return _dynamicGroups[source.id] ?? source.filters;
    }
    return source.filters;
  }

  void _ensureDynamicFilters(SearchSource source) {
    if (!source.dynamicFilters ||
        _dynamicGroups.containsKey(source.id) ||
        !_loadingSources.add(source.id)) {
      return;
    }
    unawaited(() async {
      try {
        final groups = await widget.catalog.loadFilters(source.id);
        if (!mounted) return;
        setState(() {
          _dynamicGroups[source.id] = groups;
          _drafts.putIfAbsent(
            source.id,
            () => Map<String, Object?>.of(sourceFilterValues(groups, const {})),
          );
        });
      } catch (_) {
        // Fall back to static filter declarations.
      } finally {
        _loadingSources.remove(source.id);
      }
    }());
  }

  Map<String, Object?> _values(SearchSource source) =>
      _drafts.putIfAbsent(source.id, () {
        if (source.dynamicFilters) {
          final groups = _dynamicGroups[source.id] ?? source.filters;
          return Map<String, Object?>.of(sourceFilterValues(groups, const {}));
        }
        return {
          for (final value in widget.catalog.filtersFor(source.id).entries)
            value.key: value.value,
        };
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.catalog,
    builder: (context, _) {
      final entries = widget.catalog.entries;
      final source = entries
          .where((entry) => entry.id == _sourceId)
          .firstOrNull;
      return ScrollableDialog(
        title: '搜索选项',
        titleTrailing: IconButton(
          tooltip: '搜索设置',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SearchSettingsPage()),
          ),
        ),
        onConfirm: source == null
            ? null
            : () {
                if (!widget.canSubmit()) {
                  setState(() => _error = '请输入搜索关键词');
                  return;
                }
                Navigator.pop(
                  context,
                  SearchSelection(
                    source.id,
                    Map.of(_values(source)),
                    _filterEnabled,
                    filterGroups: source.dynamicFilters
                        ? _groupsFor(source)
                        : null,
                  ),
                );
              },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('搜索于', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            SearchSources(
              entries: entries,
              selectedId: source?.id,
              onSelected: (id) => setState(() {
                _sourceId = id;
                _error = null;
              }),
            ),
            SourceFilterGroups(
              groups: source == null ? const [] : _groupsFor(source),
              values: source == null ? const {} : _values(source),
              groupPadding: const EdgeInsets.only(top: 16),
              onChanged: (key, value) =>
                  setState(() => _values(source!)[key] = value),
            ),
            const SizedBox(height: 16),
            ComicFilterOptions(
              enabled: _filterEnabled,
              matchCount: _filterEnabled == widget.filterEnabled
                  ? widget.matchCount
                  : null,
              onChanged: (value) => setState(() => _filterEnabled = value),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    },
  );
}
