import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/domain/source.dart' show SearchSource;
import 'package:oho/ui/settings/search_settings_page.dart';
import 'package:oho/ui/search/justified_choices.dart';
import 'package:oho/ui/core/comics/comic_filters.dart';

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

class SearchFilterGroups extends StatelessWidget {
  const SearchFilterGroups({
    super.key,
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
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                filter.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              JustifiedChoices(
                children: [
                  for (final option in filter.options.entries)
                    IntrinsicWidth(
                      child: ChoiceChip(
                        label: Center(child: Text(option.value)),
                        showCheckmark: false,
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
                    ),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

class SearchSelection {
  const SearchSelection(this.sourceId, this.filters, this.filterEnabled);
  final String sourceId;
  final Map<String, Object?> filters;
  final bool filterEnabled;
}

class SearchConditionsDialog extends StatefulWidget {
  const SearchConditionsDialog({
    super.key,
    required this.catalog,
    required this.canSubmit,
    required this.filterEnabled,
    required this.matchCount,
  });
  final SearchRepository catalog;
  final bool Function() canSubmit;
  final bool filterEnabled;
  final int matchCount;

  @override
  State<SearchConditionsDialog> createState() => SearchConditionsDialogState();
}

class SearchConditionsDialogState extends State<SearchConditionsDialog> {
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
                        const SizedBox(height: 4),
                        SearchSources(
                          entries: entries,
                          selectedId: source?.id,
                          onSelected: (id) => setState(() {
                            _sourceId = id;
                            _error = null;
                          }),
                        ),
                        SearchFilterGroups(
                          source: source,
                          values: source == null
                              ? const {}
                              : _values(source.id),
                          onChanged: (key, value) =>
                              setState(() => _values(source!.id)[key] = value),
                        ),
                        const SizedBox(height: 16),
                        ComicFilterOptions(
                          enabled: _filterEnabled,
                          matchCount: _filterEnabled == widget.filterEnabled
                              ? widget.matchCount
                              : null,
                          onChanged: (value) =>
                              setState(() => _filterEnabled = value),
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
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: source == null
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
                                  Map.of(_values(source.id)),
                                  _filterEnabled,
                                ),
                              );
                            },
                      child: const Text('确认'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
