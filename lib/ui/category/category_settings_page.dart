import 'package:oho/app/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CategorySettingsPage extends ConsumerWidget {
  const CategorySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(categoryCatalogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('分类设置')),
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
              final entries = catalog.entries;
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
                            buildDefaultDragHandles: false,
                            itemCount: entries.length,
                            onReorderItem: catalog.reorder,
                            itemBuilder: (context, index) =>
                                ReorderableDelayedDragStartListener(
                                  key: ValueKey(entries[index].id),
                                  index: index,
                                  child: ListTile(
                                    title: Text(entries[index].name),
                                    trailing: ReorderableDragStartListener(
                                      index: index,
                                      child: const Tooltip(
                                        message: '拖动排序',
                                        child: Icon(Icons.drag_handle),
                                      ),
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
