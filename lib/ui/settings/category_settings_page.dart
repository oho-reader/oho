import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';

class CategorySettingsPage extends ConsumerWidget {
  const CategorySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(categoryRepositoryProvider).unwrapPrevious();
    return Scaffold(
      appBar: AppBar(title: const Text('分类栏目')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '$error',
          onRetry: () => ref.invalidate(categoryRepositoryProvider),
        ),
        data: (catalog) {
          if (catalog == null) {
            return const SizedBox.expand();
          }
          return ListenableBuilder(
            listenable: catalog.preferences,
            builder: (context, _) {
              final entries = catalog.preferences.allEntries;
              if (catalog.error != null) {
                return PageError(
                  message: catalog.error!,
                  onRetry: () => ref.invalidate(categoryRepositoryProvider),
                );
              }
              return ReorderableToggleList(
                entries: [
                  for (final entry in entries)
                    ToggleListEntry(
                      id: entry.id,
                      title: entry.name,
                      enabled: catalog.preferences.isEnabled(entry.id),
                    ),
                ],
                onReorder: catalog.reorder,
                onChanged: catalog.preferences.setEnabled,
              );
            },
          );
        },
      ),
    );
  }
}
