import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/comic_filters.dart';
import 'package:oho/ui/core/comics/source_filter_groups.dart';
import 'package:oho/ui/core/feedback/scrollable_dialog.dart';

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
}) => showDialog<SourceFilterSelection>(
  context: context,
  builder: (_) => _SourceFilterDialog(
    groups: groups,
    values: values,
    filterEnabled: filterEnabled,
    matchCount: matchCount,
  ),
);

class _SourceFilterDialog extends StatefulWidget {
  const _SourceFilterDialog({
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
  State<_SourceFilterDialog> createState() => _SourceFilterDialogState();
}

class _SourceFilterDialogState extends State<_SourceFilterDialog> {
  late final _values = Map<String, Object?>.of(widget.values);
  late bool _filterEnabled = widget.filterEnabled;

  @override
  Widget build(BuildContext context) => ScrollableDialog(
    title: '筛选与排序',
    leadingAction: TextButton(
      onPressed: () => setState(() {
        for (final group in widget.groups.where((group) => group.enabled)) {
          _values.remove(group.key);
          if (group.choice(null) case final value?) {
            _values[group.key] = value;
          }
        }
      }),
      child: const Text('重置'),
    ),
    onConfirm: () => Navigator.pop(
      context,
      SourceFilterSelection(Map.of(_values), _filterEnabled),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SourceFilterGroups(
          groups: widget.groups,
          values: _values,
          onChanged: (key, value) => setState(() => _values[key] = value),
        ),
        ComicFilterOptions(
          enabled: _filterEnabled,
          matchCount: _filterEnabled == widget.filterEnabled
              ? widget.matchCount
              : null,
          onChanged: (value) => setState(() => _filterEnabled = value),
        ),
      ],
    ),
  );
}
