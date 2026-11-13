import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';

class ExploreSettingsPage extends ConsumerWidget {
  const ExploreSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(exploreRepositoryProvider).unwrapPrevious();
    return Scaffold(
      appBar: AppBar(title: const Text('探索栏目')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '$error',
          onRetry: () => ref.invalidate(exploreRepositoryProvider),
        ),
        data: (catalog) {
          if (catalog == null) return const SizedBox.expand();
          return ListenableBuilder(
            listenable: catalog.preferences,
            builder: (context, _) {
              final entries = catalog.preferences.allEntries;
              if (catalog.error != null) {
                return PageError(
                  message: catalog.error!,
                  onRetry: () => ref.invalidate(exploreRepositoryProvider),
                );
              }
              return ReorderableToggleList(
                entries: [
                  for (final entry in entries)
                    ToggleListEntry(
                      id: entry.key,
                      title: entry.label,
                      enabled: catalog.preferences.isEnabled(entry.key),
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
