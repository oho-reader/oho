import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/services/images/cached_comic_image.dart';
import 'package:oho/domain/comic.dart';

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, this.image, this.loading = false, this.onError});

  final ImageProvider? image;
  final bool loading;
  final VoidCallback? onError;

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
      image: image!,
      width: 96,
      height: 128,
      fit: BoxFit.cover,
      frameBuilder: (_, child, frame, synchronous) =>
          synchronous || frame != null ? child : skeleton,
      errorBuilder: (_, _, _) {
        onError?.call();
        return unavailable;
      },
    );
  }
}

class _MissingCoverException implements Exception {
  const _MissingCoverException();
}

/// Renders a comic cover backed by Flutter's decoded [ImageCache] via a stable
/// [CachedComicImage] key. Failed loads evict themselves and render fallback
/// until the widget is remounted or its underlying cover resource changes.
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
  ComicRepository? _content;
  Object? _coverKey;
  Object? _failedKey;
  CachedComicImage? _image;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _content?.removeListener(_cacheChanged);
    _content = widget.content;
    _content?.addListener(_cacheChanged);
    _syncImage();
  }

  void _syncImage() {
    final content = widget.content;
    if (content == null || !content.hasCoverTarget(widget.summary)) {
      _coverKey = null;
      _failedKey = null;
      _image = null;
      return;
    }
    final nextKey = content.coverKey(widget.summary);
    if (_image != null && nextKey == _coverKey) return;
    _coverKey = nextKey;
    _failedKey = null;
    final summary = widget.summary;
    _image = CachedComicImage(
      cacheKey: (content.coverScope, nextKey),
      thumbnail: true,
      read: () async {
        final bytes = await content.cover(summary);
        if (bytes == null || bytes.isEmpty) {
          throw const _MissingCoverException();
        }
        return bytes;
      },
    );
  }

  void _markFailed(Object? key) {
    if (key == null || _failedKey == key) return;
    _failedKey = key;
    scheduleMicrotask(() {
      if (mounted && _failedKey == key) setState(() {});
    });
  }

  void _cacheChanged() {
    final content = widget.content;
    if (content == null) return;
    final nextKey = content.hasCoverTarget(widget.summary)
        ? content.coverKey(widget.summary)
        : null;
    if (nextKey == _coverKey) return;
    setState(_syncImage);
  }

  @override
  void didUpdateWidget(ComicThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content) {
      _attach();
    } else if (oldWidget.summary.identity.key != widget.summary.identity.key ||
        oldWidget.summary.coverUrl != widget.summary.coverUrl) {
      _syncImage();
    }
  }

  @override
  void dispose() {
    _content?.removeListener(_cacheChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.content == null) return const ComicCover(loading: true);
    if (_image == null || _failedKey == _coverKey) return const ComicCover();
    final key = _coverKey;
    return ComicCover(image: _image, onError: () => _markFailed(key));
  }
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

Widget comicIdentityCover(
  ComicRepository? content,
  ComicIdentity identity, {
  ComicSummary? summary,
}) => ComicThumbnail(
  content: content,
  summary:
      summary ??
      ComicSummary(
        sourceId: identity.source,
        id: identity.id,
        title: identity.id,
      ),
);
