import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/reorderable_item.dart';

class ToggleListEntry {
  const ToggleListEntry({
    required this.id,
    required this.title,
    required this.enabled,
  });
  final String id;
  final String title;
  final bool enabled;
}

/// Presentation only: callers own ordering, enabled state, and persistence.
class ReorderableToggleList extends StatelessWidget {
  const ReorderableToggleList({
    super.key,
    required this.entries,
    required this.onReorder,
    required this.onChanged,
  });
  final List<ToggleListEntry> entries;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(String id, bool enabled) onChanged;

  @override
  Widget build(BuildContext context) => ReorderableListView.builder(
    padding: EdgeInsets.zero,
    buildDefaultDragHandles: false,
    proxyDecorator: buildReorderProxy,
    onReorderStart: reorderStarted,
    itemCount: entries.length,
    onReorderItem: onReorder,
    itemBuilder: (context, index) {
      final entry = entries[index];
      return ReorderableActionTile(
        key: ValueKey(entry.id),
        index: index,
        handlePadding: const EdgeInsets.symmetric(vertical: 12),
        title: Text(entry.title),
        trailing: Switch(
          value: entry.enabled,
          onChanged: (enabled) => onChanged(entry.id, enabled),
        ),
      );
    },
  );
}
