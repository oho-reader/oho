import 'package:oho/app/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'category_controller.dart';
import 'category_list_page.dart';

class CategoryPage extends ConsumerWidget {
  const CategoryPage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(categoryCatalogProvider);
    final view = ref.watch(categoryControllerProvider);
    final controller = ref.read(categoryControllerProvider.notifier);
    controller.setActive(ModalRoute.isCurrentOf(context) ?? true);
    return Scaffold(
      appBar: AppBar(
        title: const Text('分类'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: view.source == null || view.loading
                ? null
                : controller.refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: onOpenSettings,
          ),
        ],
        bottom: view.sources.isEmpty
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: DefaultTabController(
                  key: ValueKey(
                    Object.hashAll([
                      ...view.sources.map((source) => source.id),
                      view.source?.id,
                    ]),
                  ),
                  length: view.sources.length,
                  initialIndex: view.sources.indexWhere(
                    (source) => source.id == view.source?.id,
                  ),
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    onTap: (index) => controller.select(view.sources[index].id),
                    tabs: [
                      for (final source in view.sources) Tab(text: source.name),
                    ],
                  ),
                ),
              ),
      ),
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
        data: (_) {
          if (view.sources.isEmpty) {
            return const Center(child: Text('暂无已启用的漫画源'));
          }
          return Column(
            children: [
              if (view.loading) const LinearProgressIndicator(),
              if (view.preferenceError != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(view.preferenceError!),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: controller.refresh,
                  child: ListView(
                    key: PageStorageKey('category/${view.source?.id}'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (view.error != null) ...[
                        Text(view.error!),
                        TextButton(
                          onPressed: view.loading ? null : controller.refresh,
                          child: const Text('重试'),
                        ),
                      ],
                      if (!view.loading &&
                          view.error == null &&
                          view.groups.every((group) => group.items.isEmpty))
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: Text('此漫画源暂无分类')),
                        ),
                      for (final group in view.groups) ...[
                        Text(
                          group.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final entry in group.items)
                              FilledButton.tonal(
                                style: FilledButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 14,
                                  ),
                                ),
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        CategoryListPage(entry: entry),
                                  ),
                                ),
                                child: Text(entry.title),
                              ),
                          ],
                        ),
                        const SizedBox(height: 32),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
