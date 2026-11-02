import 'package:material_ui/material_ui.dart';

/// Group identity, not its display title, controls selection.
class ChapterGroupSelector extends StatelessWidget {
  const ChapterGroupSelector({
    super.key,
    required this.groups,
    required this.selected,
    required this.onSelected,
  });

  final Map<String?, String> groups;
  final String? selected;
  final ValueChanged<String?>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in groups.entries)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Semantics(
                selected: entry.key == selected,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 160),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: entry.key == selected
                            ? colors.primary
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: TextButton(
                    onPressed: onSelected == null
                        ? null
                        : () => onSelected!(entry.key),
                    style: TextButton.styleFrom(
                      foregroundColor: entry.key == selected
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      shape: const RoundedRectangleBorder(),
                    ),
                    child: Tooltip(
                      message: entry.value,
                      child: Text(
                        entry.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
