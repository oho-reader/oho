import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/filters.dart';

class SourceFilterSelection {
  const SourceFilterSelection(this.values, this.filterEnabled);

  final Map<String, Object?> values;
  final bool filterEnabled;
}

Future<SourceFilterSelection?> showSourceFilters(
  BuildContext context, {
  required List<SearchFilter> groups,
  required Map<String, Object?> values,
  required bool filterEnabled,
  required int matchCount,
}) => showModalBottomSheet<SourceFilterSelection>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _SourceFilterSheet(
    groups: groups,
    values: values,
    filterEnabled: filterEnabled,
    matchCount: matchCount,
  ),
);

class _SourceFilterSheet extends StatefulWidget {
  const _SourceFilterSheet({
    required this.groups,
    required this.values,
    required this.filterEnabled,
    required this.matchCount,
  });
  final List<SearchFilter> groups;
  final Map<String, Object?> values;
  final bool filterEnabled;
  final int matchCount;

  @override
  State<_SourceFilterSheet> createState() => _SourceFilterSheetState();
}

class _SourceFilterSheetState extends State<_SourceFilterSheet> {
  late final _values = Map<String, Object?>.of(widget.values);
  late bool _filterEnabled = widget.filterEnabled;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .8,
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('筛选与排序', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final group in widget.groups) ...[
                      Text(
                        group.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 0,
                        children: [
                          for (final option in group.options.entries)
                            ChoiceChip(
                              label: Text(option.value),
                              showCheckmark: false,
                              selected: group.multiple
                                  ? (_values[group.key] as List? ?? [])
                                        .contains(option.key)
                                  : _values[group.key] == option.key,
                              onSelected: group.enabled
                                  ? (_) => setState(() {
                                      if (group.multiple) {
                                        final values = List<String>.from(
                                          _values[group.key] as List? ?? [],
                                        );
                                        values.contains(option.key)
                                            ? values.remove(option.key)
                                            : values.add(option.key);
                                        _values[group.key] = values;
                                      } else {
                                        _values[group.key] = option.key;
                                      }
                                    })
                                  : null,
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                    ComicFilterOptions(
                      enabled: _filterEnabled,
                      matchCount: _filterEnabled == widget.filterEnabled
                          ? widget.matchCount
                          : null,
                      onChanged: (value) =>
                          setState(() => _filterEnabled = value),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    for (final group in widget.groups.where(
                      (group) => group.enabled,
                    )) {
                      _values.remove(group.key);
                      if (group.choice(null) case final value?) {
                        _values[group.key] = value;
                      }
                    }
                  }),
                  child: const Text('重置'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(
                    context,
                    SourceFilterSelection(Map.of(_values), _filterEnabled),
                  ),
                  child: const Text('应用'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
