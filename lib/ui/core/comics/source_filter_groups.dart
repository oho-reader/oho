import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/justified_choices.dart';

/// Renders source-declared filter groups with unified justified chip rows.
class SourceFilterGroups extends StatelessWidget {
  const SourceFilterGroups({
    super.key,
    required this.groups,
    required this.values,
    required this.onChanged,
    this.groupPadding = const EdgeInsets.only(bottom: 16),
  });

  final List<SearchFilter> groups;
  final Map<String, Object?> values;
  final void Function(String key, Object? value) onChanged;
  final EdgeInsetsGeometry groupPadding;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final group in groups)
        Padding(
          padding: groupPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(group.label, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              JustifiedChoices(
                children: [
                  for (final option in group.options.entries)
                    IntrinsicWidth(
                      child: ChoiceChip(
                        label: Center(child: Text(option.value)),
                        showCheckmark: false,
                        selected: group.multiple
                            ? (values[group.key] as List? ?? []).contains(
                                option.key,
                              )
                            : values[group.key] == option.key,
                        onSelected: group.enabled
                            ? (_) {
                                if (group.multiple) {
                                  final selected = List<String>.from(
                                    values[group.key] as List? ?? [],
                                  );
                                  selected.contains(option.key)
                                      ? selected.remove(option.key)
                                      : selected.add(option.key);
                                  onChanged(group.key, selected);
                                } else {
                                  onChanged(group.key, option.key);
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
