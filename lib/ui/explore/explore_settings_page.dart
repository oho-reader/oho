import 'package:oho/app/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/page_error.dart';

class ExploreSettingsPage extends ConsumerWidget {
  const ExploreSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(exploreCatalogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('探索')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '$error',
          onRetry: () => ref.invalidate(exploreCatalogProvider),
        ),
        data: (catalog) {
          if (catalog == null) return const SizedBox.expand();
          return ListenableBuilder(
            listenable: catalog.model,
            builder: (context, _) {
              final entries = catalog.model.allEntries;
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
                          value: catalog.model.isEnabled(entries[index].key),
                          onChanged: (enabled) => catalog.model.setEnabled(
                            entries[index].key,
                            enabled,
                          ),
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
