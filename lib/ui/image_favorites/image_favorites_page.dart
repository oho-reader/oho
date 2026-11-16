import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/ui/image_favorites/favorite_image.dart';
import 'package:oho/ui/image_favorites/favorite_image_viewer.dart';
import 'package:oho/ui/image_favorites/image_favorites_filter_dialog.dart';
import 'package:oho/ui/image_favorites/image_favorites_view_model.dart';

class ImageFavoritesPage extends ConsumerWidget {
  const ImageFavoritesPage({super.key});

  Future<void> _batch(
    BuildContext context,
    ImageFavoritesViewModel model,
    List<ImageFavorite> items, {
    required bool remove,
  }) async {
    if (remove &&
        await showConfirmationDialog(
              context,
              title: '确定取消收藏吗？',
              destructive: true,
            ) !=
            true) {
      return;
    }
    if (!context.mounted) return;
    try {
      final result = await model.runBatch(items, remove: remove);
      if (result == null || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('成功 ${result.succeeded} 张，失败 ${result.failed} 张'),
        ),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = ref.watch(imageFavoritesProvider);
    final model = ref.watch(imageFavoritesViewModelProvider);
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final items = values.asData?.value ?? const <ImageFavorite>[];
        final visible = model.filter(items);
        final selectedCount = visible
            .where((v) => model.selected.contains(v.key))
            .length;
        return PopScope(
          canPop: !model.busy && !model.selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !model.busy && model.selecting) {
              model.toggleSelecting();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              leading: model.selecting
                  ? IconButton(
                      tooltip: '取消选择',
                      onPressed: model.busy ? null : model.toggleSelecting,
                      icon: const Icon(Icons.close),
                    )
                  : null,
              title: Text(model.selecting ? '已选 $selectedCount 张' : '图片收藏'),
              actions: model.selecting
                  ? [
                      IconButton(
                        tooltip: '全选',
                        visualDensity: VisualDensity.compact,
                        onPressed: model.busy || visible.isEmpty
                            ? null
                            : () => model.selectAll(visible),
                        icon: const Icon(Icons.select_all),
                      ),
                      IconButton(
                        tooltip: '全不选',
                        visualDensity: VisualDensity.compact,
                        onPressed: model.busy ? null : model.clearSelection,
                        icon: const Icon(Icons.deselect),
                      ),
                      IconButton(
                        tooltip: '反选',
                        visualDensity: VisualDensity.compact,
                        onPressed: model.busy || visible.isEmpty
                            ? null
                            : () => model.invertSelection(visible),
                        icon: const Icon(Icons.flip_to_back),
                      ),
                      PopupMenuButton<String>(
                        tooltip: '操作',
                        enabled: !model.busy && selectedCount > 0,
                        icon: const Icon(Icons.more_vert),
                        onSelected: (action) => _batch(
                          context,
                          model,
                          visible,
                          remove: action == 'remove',
                        ),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'download', child: Text('下载图片')),
                          PopupMenuItem(
                            value: 'remove',
                            child: DestructiveMenuLabel('取消收藏'),
                          ),
                        ],
                      ),
                    ]
                  : [
                      IconButton(
                        tooltip: '筛选',
                        icon: Icon(
                          model.sourceId != null || model.comicKey != null
                              ? Icons.filter_alt
                              : Icons.filter_alt_outlined,
                        ),
                        onPressed: model.selecting || model.busy
                            ? null
                            : () async {
                                final registry = ref.read(
                                  sourceRegistryProvider,
                                );
                                final filter =
                                    await showImageFavoritesFilterDialog(
                                      context,
                                      items: items,
                                      sourceNames: {
                                        for (final item in items)
                                          item.comic.sourceId:
                                              registry
                                                  ?.records[item.comic.sourceId]
                                                  ?.manifest
                                                  .name ??
                                              item.comic.sourceId,
                                      },
                                      initial: (
                                        sourceId: model.sourceId,
                                        comicKey: model.comicKey,
                                      ),
                                    );
                                if (filter == null || !context.mounted) return;
                                model.setSource(filter.sourceId, items);
                                model.setComic(filter.comicKey);
                              },
                      ),
                      IconButton(
                        tooltip: model.masonry ? '切换为画廊' : '切换为瀑布流',
                        icon: Icon(
                          model.masonry
                              ? Icons.grid_view
                              : Icons.view_quilt_outlined,
                        ),
                        onPressed: model.busy
                            ? null
                            : () async {
                                try {
                                  await model.toggleLayout();
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('未能保存布局设置')),
                                    );
                                  }
                                }
                              },
                      ),
                      IconButton(
                        tooltip: '多选',
                        icon: const Icon(Icons.checklist),
                        onPressed: model.busy ? null : model.toggleSelecting,
                      ),
                    ],
            ),
            body: Column(
              children: [
                if (model.busy) ...[
                  LinearProgressIndicator(
                    value: model.total == 0
                        ? null
                        : model.completed / model.total,
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text('正在处理 ${model.completed} / ${model.total}'),
                  ),
                ],
                Expanded(
                  child: values.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Center(
                      child: TextButton(
                        onPressed: () => ref.invalidate(imageFavoritesProvider),
                        child: const Text('加载失败，重试'),
                      ),
                    ),
                    data: (_) => _ImageGrid(items: visible, model: model),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({required this.items, required this.model});
  final List<ImageFavorite> items;
  final ImageFavoritesViewModel model;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    Widget tile(BuildContext context, int index) {
      final value = items[index];
      final selected = model.selected.contains(value.key);
      return Semantics(
        label: '收藏图片 ${index + 1}',
        selected: model.selecting ? selected : null,
        child: InkWell(
          key: ValueKey(value.key),
          onTap: model.busy
              ? null
              : () {
                  if (model.selecting) {
                    model.toggle(value.key);
                  } else {
                    openFavoriteImage(context, items, index);
                  }
                },
          child: Stack(
            children: [
              if (model.masonry)
                FavoriteImage(value: value, thumbnail: true)
              else
                AspectRatio(
                  aspectRatio: 3 / 4,
                  child: FavoriteImage(
                    value: value,
                    fit: BoxFit.cover,
                    thumbnail: true,
                  ),
                ),
              if (model.selecting)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Icon(
                    selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : Colors.white,
                    shadows: const [Shadow(blurRadius: 4)],
                  ),
                ),
            ],
          ),
        ),
      );
    }

    const delegate = SliverSimpleGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 240,
    );
    if (model.masonry) {
      return MasonryGridView.builder(
        key: const PageStorageKey('favorite-masonry'),
        padding: const EdgeInsets.all(16),
        gridDelegate: delegate,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        itemCount: items.length,
        itemBuilder: tile,
      );
    }
    return GridView.builder(
      key: const PageStorageKey('favorite-gallery'),
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 3 / 4,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: tile,
    );
  }
}
