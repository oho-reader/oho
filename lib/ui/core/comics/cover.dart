import 'package:oho/ui/core/comics/state.dart';

import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, this.image, this.loading = false});

  ComicCover.snapshot(
    AsyncSnapshot<Uint8List?> snapshot, {
    super.key,
    bool pending = false,
  }) : image = snapshot.hasData && !snapshot.hasError
           ? comicImageProvider(snapshot.data!, cacheWidth: 288)
           : null,
       loading =
           !snapshot.hasData &&
           !snapshot.hasError &&
           (pending || snapshot.connectionState == ConnectionState.waiting);

  final ImageProvider? image;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).colorScheme.surfaceContainerHighest;
    final unavailable = SizedBox(
      width: 96,
      height: 128,
      child: ColoredBox(
        color: background,
        child: const Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
    final skeleton = SizedBox(
      width: 96,
      height: 128,
      child: ColoredBox(color: background),
    );
    if (loading) return skeleton;
    if (image == null) return unavailable;
    return Image(
      image: ResizeImage(image!, width: 288),
      width: 96,
      height: 128,
      fit: BoxFit.cover,
      frameBuilder: (_, child, frame, synchronous) =>
          synchronous || frame != null ? child : skeleton,
      errorBuilder: (_, _, _) => unavailable,
    );
  }
}

/// Loads and touches covers only while visible on the active route. Reentry
/// checks the shared cache again and allows failed requests to be retried.
class ComicThumbnail extends StatefulWidget {
  const ComicThumbnail({
    super.key,
    required this.content,
    required this.summary,
  });
  final ComicRepository? content;
  final ComicSummary summary;
  @override
  State<ComicThumbnail> createState() => _ComicThumbnailState();
}

class _ComicThumbnailState extends State<ComicThumbnail> {
  Future<Uint8List?>? _bytes;
  ComicCache? _cache;
  Listenable? _downloads;
  ScrollPosition? _position;
  Object? _coverKey;
  bool _scheduled = false;
  bool _active = true;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _cache?.removeListener(_cacheChanged);
    _downloads?.removeListener(_cacheChanged);
    _downloads = widget.content?.downloads;
    _downloads?.addListener(_cacheChanged);
    _cache = widget.content?.cache;
    _cache?.addListener(_cacheChanged);
    _coverKey = widget.content?.thumbnailKey(widget.summary);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.removeListener(_schedule);
    _position = Scrollable.maybeOf(context)?.position;
    _position?.addListener(_schedule);
    _active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _schedule();
  }

  void _cacheChanged() {
    final key = widget.content?.thumbnailKey(widget.summary);
    if (key == _coverKey) return;
    setState(() {
      _coverKey = key;
      _bytes = null;
      _visible = false;
    });
    _schedule();
  }

  void _schedule() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      if (!_active) {
        _visible = false;
        return;
      }
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport != null) {
        final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
        if (!(origin & box.size).overlaps(viewport.paintBounds)) {
          _visible = false;
          return;
        }
      }
      final content = widget.content;
      final entering = !_visible;
      _visible = true;
      if (content != null && entering) content.touchThumbnail(widget.summary);
      if (_bytes != null && !entering) return;
      if (content != null) {
        final bytes = content.thumbnail(widget.summary);
        setState(() {
          _bytes = bytes;
        });
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(ComicThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content ||
        oldWidget.summary.identity.key != widget.summary.identity.key ||
        oldWidget.summary.coverUrl != widget.summary.coverUrl) {
      _bytes = null;
      _visible = false;
      _listen();
      _schedule();
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_schedule);
    _cache?.removeListener(_cacheChanged);
    _downloads?.removeListener(_cacheChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    initialData: widget.content?.cachedThumbnail(widget.summary),
    builder: (_, snapshot) => ComicCover.snapshot(
      snapshot,
      pending: _bytes == null && widget.content != null,
    ),
  );
}

/// Reads through the content contract instead of knowing private file paths.
class ChapterCover extends StatefulWidget {
  const ChapterCover({super.key, this.chapter});
  final ChapterContent? chapter;

  @override
  State<ChapterCover> createState() => _ChapterCoverState();
}

class _ChapterCoverState extends State<ChapterCover> {
  Future<Uint8List>? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.chapter?.readPage(0);
  }

  @override
  void didUpdateWidget(ChapterCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter != widget.chapter) {
      _bytes = widget.chapter?.readPage(0);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}

/// One favorite/progress marker for covers in every list and grid.
class ComicCoverBadge extends StatelessWidget {
  const ComicCoverBadge({super.key, required this.isFavorite, this.label});

  final bool isFavorite;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: const BorderRadius.only(bottomRight: Radius.circular(6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isFavorite)
              Icon(Icons.bookmark, size: 16, color: colors.onPrimary),
            if (isFavorite && label != null) const SizedBox(width: 4),
            if (label != null)
              Text(
                label!,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colors.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

final readingContentProvider = FutureProvider<ComicRepository>(
  (ref) async {
    final catalog = ref.watch(localCatalogProvider);
    final comics = await ref.watch(localComicsProvider.future);
    return ComicRepository(
      local: catalog,
      sources: ref.watch(sourceCatalogProvider),
      downloads: ref.watch(downloadsProvider),
      localRecords: comics,
      cache: ref.watch(sharedComicCacheProvider),
    );
  },
  dependencies: [
    localCatalogProvider,
    sourceCatalogProvider,
    downloadsProvider,
    localComicsProvider,
    sharedComicCacheProvider,
  ],
);

Widget comicIdentityCover(
  ComicRepository? content,
  ComicIdentity identity, {
  ComicSummary? summary,
}) => identity.source == 'local'
    ? ChapterCover(chapter: content?.cachedChapter(identity))
    : ComicThumbnail(
        content: content,
        summary:
            summary ??
            ComicSummary(
              sourceId: identity.source,
              id: identity.id,
              title: identity.id,
            ),
      );
