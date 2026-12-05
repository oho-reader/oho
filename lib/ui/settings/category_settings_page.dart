import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_settings_page.dart';

class CategorySettingsPage extends ConsumerWidget {
  const CategorySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ReorderableToggleSettingsPage(
        title: '分类栏目',
        value: ref.watch(categoryRepositoryProvider).unwrapPrevious(),
        onRetry: () => ref.invalidate(categoryRepositoryProvider),
        listenable: (catalog) => catalog.preferences,
        errorOf: (catalog) => catalog.error,
        entries: (catalog) => [
          for (final entry in catalog.preferences.allEntries)
            ToggleListEntry(
              id: entry.id,
              title: entry.name,
              enabled: catalog.preferences.isEnabled(entry.id),
            ),
        ],
        onReorder: (catalog, oldIndex, newIndex) =>
            catalog.reorder(oldIndex, newIndex),
        onChanged: (catalog, id, enabled) =>
            catalog.preferences.setEnabled(id, enabled),
      );
}
