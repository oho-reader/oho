import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../services/comics/comics.dart';
import '../../services/reader/images.dart';

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, this.image, this.loading = false});

  ComicCover.snapshot(AsyncSnapshot<Uint8List?> snapshot, {super.key})
    : image = snapshot.hasData && !snapshot.hasError
          ? comicImageProvider(snapshot.data!, cacheWidth: 288)
          : null,
      loading =
          !snapshot.hasData &&
          !snapshot.hasError &&
          snapshot.connectionState == ConnectionState.waiting;

  final ImageProvider? image;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    const unavailable = SizedBox(
      width: 96,
      height: 128,
      child: Icon(Icons.broken_image_outlined),
    );
    const blank = SizedBox(width: 96, height: 128);
    if (loading) return blank;
    if (image == null) return unavailable;
    return Image(
      image: ResizeImage(image!, width: 288),
      width: 96,
      height: 128,
      fit: BoxFit.cover,
      frameBuilder: (_, child, frame, synchronous) =>
          synchronous || frame != null ? child : blank,
      errorBuilder: (_, _, _) => unavailable,
    );
  }
}

/// Starts cover IO only when the content or cover identity changes, never on
/// unrelated history/favorite rebuilds. Errors remain a placeholder.
class ComicThumbnail extends StatefulWidget {
  const ComicThumbnail({
    super.key,
    required this.content,
    required this.summary,
  });
  final ComicsService? content;
  final ComicSummary summary;
  @override
  State<ComicThumbnail> createState() => _ComicThumbnailState();
}

class _ComicThumbnailState extends State<ComicThumbnail> {
  Future<Uint8List?>? _bytes;
  @override
  void initState() {
    super.initState();
    _bytes = widget.content?.thumbnail(widget.summary);
  }

  @override
  void didUpdateWidget(ComicThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content ||
        oldWidget.summary.identity.key != widget.summary.identity.key ||
        oldWidget.summary.coverUrl != widget.summary.coverUrl) {
      _bytes = widget.content?.thumbnail(widget.summary);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}

/// Reads through the content contract instead of knowing private file paths.
class ChapterCover extends StatefulWidget {
  const ChapterCover({super.key, this.chapter});
  final ReadingChapter? chapter;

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
