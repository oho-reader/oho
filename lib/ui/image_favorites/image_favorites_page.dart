import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/images/save_image.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/ui/image_favorites/image_favorites_view_model.dart';
import 'package:oho/ui/reader/reading_navigation.dart';

class ImageFavoritesPage extends ConsumerWidget {
  const ImageFavoritesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = ref.watch(imageFavoritesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('图片收藏')),
      body: values.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(imageFavoritesProvider),
            child: const Text('加载失败，重试'),
          ),
        ),
        data: (items) => items.isEmpty
            ? const Center(child: Text('还没有收藏图片'))
            : GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 240,
                  childAspectRatio: .65,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final value = items[index];
                  return InkWell(
                    onTap: () => openFavoriteImage(context, items, index),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SizedBox(
                            width: double.infinity,
                            child: FavoriteImage(value: value),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          value.comic.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          value.caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

Future<void> openFavoriteImage(
  BuildContext context,
  List<ImageFavorite> items,
  int index,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _FavoriteViewer(initialItems: items, initialIndex: index),
  ),
);

class FavoriteImage extends ConsumerWidget {
  const FavoriteImage({
    super.key,
    required this.value,
    this.fit = BoxFit.contain,
  });
  final ImageFavorite value;
  final BoxFit fit;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(favoriteImageProvider(value))
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton.icon(
            onPressed: () => ref.invalidate(favoriteImageProvider(value)),
            icon: const Icon(Icons.broken_image_outlined),
            label: const Text('重试'),
          ),
        ),
        data: (bytes) => Image(
          image: comicImageProvider(bytes),
          fit: fit,
          errorBuilder: (_, _, _) =>
              const Center(child: Icon(Icons.broken_image_outlined)),
        ),
      );
}

class _FavoriteViewer extends ConsumerStatefulWidget {
  const _FavoriteViewer({
    required this.initialItems,
    required this.initialIndex,
  });
  final List<ImageFavorite> initialItems;
  final int initialIndex;
  @override
  ConsumerState<_FavoriteViewer> createState() => _FavoriteViewerState();
}

class _FavoriteViewerState extends ConsumerState<_FavoriteViewer> {
  late final _controller = PageController(initialPage: widget.initialIndex);
  late final _items = widget.initialItems.toList();
  late int _index = widget.initialIndex;
  bool _busy = false;

  Future<void> _action(String action) async {
    if (_busy) return;
    final value = _items[_index];
    setState(() => _busy = true);
    try {
      if (action == 'open') {
        final comics = ref.read(comicRepositoryProvider);
        final directory = comics.directory(
          value.comic.identity,
          gallery: value.comic.readingMode == 'gallery',
        );
        await ReadingNavigation(
          history: ref.read(historyRepositoryProvider),
          readLater: ref.read(readLaterRepositoryProvider),
          log: ref.read(appLogProvider),
        ).open(
          context,
          comic: value.comic.identity,
          summary: value.comic,
          chapterDirectory: directory,
          explicitChapterId: value.chapterId,
          explicitPageIndex: value.pageIndex,
          loadChapter: (id) => comics.chapter(value.comic.identity, id),
          adjacentChapter: directory.adjacent,
        );
      } else if (action == 'download') {
        final bytes = await ref
            .read(imageFavoritesRepositoryProvider)
            .image(value);
        if (await saveReaderImage(bytes) && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('图片已保存')));
        }
      } else {
        await ref.read(imageFavoritesRepositoryProvider).remove(value);
        if (!mounted) return;
        if (_items.length == 1) {
          Navigator.pop(context);
          return;
        }
        setState(() {
          final currentKey = _items[_index].key;
          final removed = _items.indexWhere((item) => item.key == value.key);
          _items.removeAt(removed);
          final current = _items.indexWhere((item) => item.key == currentKey);
          _index = current < 0 ? removed.clamp(0, _items.length - 1) : current;
        });
        _controller.jumpToPage(_index);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _items[_index];
    return Scaffold(
      appBar: AppBar(
        title: Text('${_index + 1} / ${_items.length}'),
        actions: [
          PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: _action,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'open', child: Text('在作品中打开')),
              PopupMenuItem(value: 'download', child: Text('下载图片')),
              PopupMenuItem(value: 'remove', child: Text('取消收藏')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: _items.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (_, index) => InteractiveViewer(
                key: ValueKey(_items[index].key),
                minScale: 1,
                maxScale: 5,
                child: SizedBox.expand(
                  child: FavoriteImage(value: _items[index]),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: ListTile(
              title: Text(value.comic.title),
              subtitle: Text(value.caption),
            ),
          ),
        ],
      ),
    );
  }
}
