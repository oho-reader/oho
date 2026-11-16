import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/images/save_image.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/image_favorites/favorite_image.dart';
import 'package:oho/ui/reader/reading_navigation.dart';

Future<void> openFavoriteImage(
  BuildContext context,
  List<ImageFavorite> items,
  int index,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _FavoriteViewer(initialItems: items, initialIndex: index),
  ),
);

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
  final _transform = TransformationController();
  late final _items = widget.initialItems.toList();
  late int _index = widget.initialIndex;
  bool _busy = false;
  double _scale = 1;
  Size _viewport = Size.zero;
  Offset _doubleTapPosition = Offset.zero;
  final _pointers = <int>{};

  @override
  void initState() {
    super.initState();
    _transform.addListener(_zoomChanged);
  }

  void _zoomChanged() {
    setState(() => _scale = _transform.value.getMaxScaleOnAxis());
  }

  void _setScale(double value, [Offset? position]) {
    final scale = value.clamp(1.0, 5.0);
    final point = position ?? Offset(_viewport.width / 2, _viewport.height / 2);
    final scene = _transform.toScene(point);
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(
        0,
        3,
        (point.dx - scene.dx * scale).clamp(
          -_viewport.width * (scale - 1),
          0.0,
        ),
      )
      ..setEntry(
        1,
        3,
        (point.dy - scene.dy * scale).clamp(
          -_viewport.height * (scale - 1),
          0.0,
        ),
      );
  }

  void _turn(int index) {
    _transform.value = Matrix4.identity();
    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  Future<void> _action(String action) async {
    if (_busy) return;
    final value = _items[_index];
    if (action == 'remove') {
      final confirmed = await showConfirmationDialog(
        context,
        title: '确定取消收藏吗？',
        destructive: true,
      );
      if (confirmed != true || !mounted) return;
    }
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
          _items.removeAt(_index);
          _index = _index.clamp(0, _items.length - 1);
        });
        _transform.value = Matrix4.identity();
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
    _transform.removeListener(_zoomChanged);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _items[_index];
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            value.comic.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  _viewport = constraints.biggest;
                  return Listener(
                    onPointerDown: (event) =>
                        setState(() => _pointers.add(event.pointer)),
                    onPointerUp: (event) =>
                        setState(() => _pointers.remove(event.pointer)),
                    onPointerCancel: (event) =>
                        setState(() => _pointers.remove(event.pointer)),
                    child: PageView.builder(
                      controller: _controller,
                      physics: _busy || _scale > 1.01 || _pointers.length > 1
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      itemCount: _items.length,
                      onPageChanged: (index) {
                        setState(() => _index = index);
                        _transform.value = Matrix4.identity();
                      },
                      itemBuilder: (_, index) => GestureDetector(
                        onDoubleTapDown: (details) =>
                            _doubleTapPosition = details.localPosition,
                        onDoubleTap: () => _setScale(
                          _scale > 1.01 ? 1 : 2.5,
                          _doubleTapPosition,
                        ),
                        child: InteractiveViewer(
                          key: ValueKey(_items[index].key),
                          transformationController: _transform,
                          panEnabled: _scale > 1.01,
                          minScale: 1,
                          maxScale: 5,
                          child: SizedBox.expand(
                            child: FavoriteImage(value: _items[index]),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: '上一张',
                    onPressed: _busy || _index == 0
                        ? null
                        : () => _turn(_index - 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: '缩小',
                    onPressed: _scale <= 1.01
                        ? null
                        : () => _setScale(_scale - .5),
                    icon: const Icon(Icons.zoom_out),
                  ),
                  IconButton(
                    tooltip: '重置缩放',
                    onPressed: _scale <= 1.01 ? null : () => _setScale(1),
                    icon: const Icon(Icons.fit_screen),
                  ),
                  IconButton(
                    tooltip: '放大',
                    onPressed: _scale >= 5
                        ? null
                        : () => _setScale(_scale + .5),
                    icon: const Icon(Icons.zoom_in),
                  ),
                  IconButton(
                    tooltip: '下一张',
                    onPressed: _busy || _index == _items.length - 1
                        ? null
                        : () => _turn(_index + 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
