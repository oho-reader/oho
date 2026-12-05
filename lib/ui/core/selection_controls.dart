import 'package:material_ui/material_ui.dart';

/// Shared select-all / clear / invert action buttons for multi-select bars.
List<Widget> selectionControlButtons({
  required VoidCallback? onSelectAll,
  required VoidCallback? onClear,
  required VoidCallback? onInvert,
  String selectAllTooltip = '全选',
  String clearTooltip = '全不选',
  String invertTooltip = '反选',
  bool compact = true,
}) {
  final density = compact ? VisualDensity.compact : null;
  return [
    IconButton(
      tooltip: selectAllTooltip,
      visualDensity: density,
      onPressed: onSelectAll,
      icon: const Icon(Icons.select_all),
    ),
    IconButton(
      tooltip: clearTooltip,
      visualDensity: density,
      onPressed: onClear,
      icon: const Icon(Icons.deselect),
    ),
    IconButton(
      tooltip: invertTooltip,
      visualDensity: density,
      onPressed: onInvert,
      icon: const Icon(Icons.flip_to_back),
    ),
  ];
}
