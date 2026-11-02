import 'package:oho/app/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CategorySettingsPage extends ConsumerWidget {
  const CategorySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(categoryCatalogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('分类')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$error'),
              TextButton(
                onPressed: () => ref.invalidate(categoryCatalogProvider),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
        data: (catalog) {
          if (catalog == null) {
            return const Center(child: Text('暂无已启用的漫画源'));
          }
          return ListenableBuilder(
            listenable: catalog.model,
            builder: (context, _) {
              final entries = catalog.model.allEntries;
              return Column(
                children: [
                  if (catalog.error != null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(catalog.error!),
                    ),
                  Expanded(
                    child: entries.isEmpty
                        ? const Center(child: Text('暂无已启用的漫画源'))
                        : ReorderableListView.builder(
                            padding: EdgeInsets.zero,
                            buildDefaultDragHandles: false,
                            itemCount: entries.length,
                            onReorderItem: catalog.reorder,
                            itemBuilder: (context, index) => ListTile(
                              key: ValueKey(entries[index].id),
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
                              title: Text(entries[index].name),
                              trailing: Switch(
                                value: catalog.model.isEnabled(
                                  entries[index].id,
                                ),
                                onChanged: (enabled) => catalog.model
                                    .setEnabled(entries[index].id, enabled),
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
