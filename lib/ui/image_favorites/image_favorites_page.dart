import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/image_favorites/favorite_image.dart';
import 'package:oho/ui/image_favorites/favorite_image_viewer.dart';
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
              title: const Text('图片收藏'),
              actions: [
                IconButton(
                  tooltip: model.masonry ? '切换为画廊' : '切换为瀑布流',
                  icon: Icon(
                    model.masonry ? Icons.grid_view : Icons.view_quilt_outlined,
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
                  tooltip: model.selecting ? '取消选择' : '多选',
                  icon: Icon(model.selecting ? Icons.close : Icons.checklist),
                  onPressed: model.busy ? null : model.toggleSelecting,
                ),
              ],
            ),
            body: Column(
              children: [
                if (items.isNotEmpty ||
                    model.sourceId != null ||
                    model.comicKey != null)
                  _Filters(items: items, model: model),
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
            bottomNavigationBar: !model.selecting
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Wrap(
                        alignment: WrapAlignment.spaceAround,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Text('已选 $selectedCount 张'),
                          TextButton(
                            onPressed: model.busy || visible.isEmpty
                                ? null
                                : () => model.selectAll(visible),
                            child: Text(
                              visible.isNotEmpty &&
                                      selectedCount == visible.length
                                  ? '取消全选'
                                  : '全选',
                            ),
                          ),
                          IconButton(
                            tooltip: '下载所选图片',
                            icon: const Icon(Icons.download_outlined),
                            onPressed: model.busy || selectedCount == 0
                                ? null
                                : () => _batch(
                                    context,
                                    model,
                                    visible,
                                    remove: false,
                                  ),
                          ),
                          IconButton(
                            tooltip: '取消收藏所选图片',
                            icon: const Icon(Icons.favorite_border),
                            onPressed: model.busy || selectedCount == 0
                                ? null
                                : () => _batch(
                                    context,
                                    model,
                                    visible,
                                    remove: true,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _Filters extends ConsumerWidget {
  const _Filters({required this.items, required this.model});
  final List<ImageFavorite> items;
  final ImageFavoritesViewModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registry = ref.watch(sourceRegistryProvider);
    final sources = items.map((v) => v.comic.sourceId).toSet().toList()..sort();
    final comics = {
      for (final item in items)
        if (model.sourceId == null || item.comic.sourceId == model.sourceId)
          item.comic.identity.key: item.comic,
    };
    final enabled = !model.selecting && !model.busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              hint: const Text('全部来源'),
              value: sources.contains(model.sourceId) ? model.sourceId : null,
              items: [
                const DropdownMenuItem(value: '', child: Text('全部来源')),
                for (final id in sources)
                  DropdownMenuItem(
                    value: id,
                    child: Text(
                      registry?.records[id]?.manifest.name ?? id,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: !enabled
                  ? null
                  : (value) =>
                        model.setSource(value == '' ? null : value, items),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              hint: const Text('全部作品'),
              value: comics.containsKey(model.comicKey) ? model.comicKey : null,
              items: [
                const DropdownMenuItem(value: '', child: Text('全部作品')),
                for (final entry in comics.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Text(
                      entry.value.title,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: !enabled
                  ? null
                  : (value) => model.setComic(value == '' ? null : value),
            ),
          ),
        ],
      ),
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
                FavoriteImage(value: value)
              else
                AspectRatio(
                  aspectRatio: 1,
                  child: FavoriteImage(value: value, fit: BoxFit.cover),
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
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 240,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: tile,
    );
  }
}
