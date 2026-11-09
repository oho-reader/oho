import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

class ExploreSettingsPage extends ConsumerWidget {
  const ExploreSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(exploreCatalogProvider).unwrapPrevious();
    return Scaffold(
      appBar: AppBar(title: const Text('探索栏目')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '$error',
          onRetry: () => ref.invalidate(exploreCatalogProvider),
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
                  onRetry: () => ref.invalidate(exploreCatalogProvider),
                );
              }
              return Column(
                children: [
                  Expanded(
                    child: ReorderableListView.builder(
                      padding: EdgeInsets.zero,
                      buildDefaultDragHandles: false,
                      itemCount: entries.length,
                      onReorderItem: catalog.reorder,
                      itemBuilder: (context, index) => ListTile(
                        key: ValueKey(entries[index].key),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Tooltip(
                              message: '拖动排序',
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ),
                        title: Text(entries[index].label),
                        trailing: Switch(
                          value: catalog.preferences.isEnabled(
                            entries[index].key,
                          ),
                          onChanged: (enabled) => catalog.preferences
                              .setEnabled(entries[index].key, enabled),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
