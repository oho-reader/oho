import 'package:material_ui/material_ui.dart';

/// Scrollable start-aligned AppBar tab strip keyed by its tab IDs and selection.
class ScrollableAppBarTabs extends StatelessWidget
    implements PreferredSizeWidget {
  const ScrollableAppBarTabs({
    super.key,
    required this.ids,
    required this.labels,
    required this.selectedId,
    required this.onSelect,
  });

  final List<String> ids;
  final List<String> labels;
  final String? selectedId;
  final ValueChanged<String> onSelect;

  @override
  Size get preferredSize => const Size.fromHeight(48);

  @override
  Widget build(BuildContext context) {
    final index = ids.indexOf(selectedId ?? '');
    return SizedBox(
      height: 48,
      child: DefaultTabController(
        key: ValueKey(Object.hashAll([...ids, selectedId])),
        length: ids.length,
        initialIndex: index < 0 ? 0 : index,
        child: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          onTap: (i) => onSelect(ids[i]),
          tabs: [for (final label in labels) Tab(text: label)],
        ),
      ),
    );
  }
}
