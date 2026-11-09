import 'package:material_ui/material_ui.dart';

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
    itemCount: entries.length,
    onReorderItem: onReorder,
    itemBuilder: (context, index) {
      final entry = entries[index];
      return ListTile(
        key: ValueKey(entry.id),
        leading: ReorderableDragStartListener(
          index: index,
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Tooltip(
              message: '拖动排序',
              triggerMode: TooltipTriggerMode.manual,
              child: Icon(Icons.drag_handle),
            ),
          ),
        ),
        title: Text(entry.title),
        trailing: Switch(
          value: entry.enabled,
          onChanged: (enabled) => onChanged(entry.id, enabled),
        ),
      );
    },
  );
}
