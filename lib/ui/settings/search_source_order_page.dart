import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';

class SearchSourceOrderPage extends ConsumerWidget {
  const SearchSourceOrderPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(searchRepositoryProvider).unwrapPrevious();
    return Scaffold(
      appBar: AppBar(title: const Text('搜索源')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '读取漫画源失败：$error',
          onRetry: () => ref.invalidate(searchRepositoryProvider),
        ),
        data: (catalog) => catalog == null
            ? const SizedBox.expand()
            : ListenableBuilder(
                listenable: catalog,
                builder: (context, _) {
                  final entries = catalog.preferences.allEntries;
                  if (catalog.error != null) {
                    return PageError(
                      message: catalog.error!,
                      onRetry: () => ref.invalidate(searchRepositoryProvider),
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
              ),
      ),
    );
  }
}
