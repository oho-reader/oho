import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

class SearchSourceOrderPage extends ConsumerWidget {
  const SearchSourceOrderPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(searchCatalogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('漫画源管理')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(searchCatalogProvider),
            child: const Text('读取漫画源失败，点击重试'),
          ),
        ),
        data: (catalog) => catalog == null
            ? const Center(child: Text('暂无可搜索的漫画源'))
            : ListenableBuilder(
                listenable: catalog,
                builder: (context, _) {
                  final entries = catalog.model.allEntries;
                  return Column(
                    children: [
                      if (catalog.error case final message?)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(message),
                        ),
                      Expanded(
                        child: entries.isEmpty
                            ? const Center(child: Text('暂无可搜索的漫画源'))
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
                                      padding: EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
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
              ),
      ),
    );
  }
}
