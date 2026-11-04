import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/search.dart';
import 'package:oho/domain/source.dart' show SearchSource;
import 'package:oho/ui/settings/search.dart';
import 'package:oho/ui/core/comics/filters.dart';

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
                              SearchSelection(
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
