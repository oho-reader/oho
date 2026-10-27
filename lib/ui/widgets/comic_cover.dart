import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../content/reading_chapter.dart';

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, this.image});
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    const unavailable = SizedBox(
      width: 96,
      height: 128,
      child: Icon(Icons.broken_image_outlined),
    );
    if (image == null) return unavailable;
    return Image(
      image: ResizeImage(image!, width: 288),
      width: 96,
      height: 128,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => unavailable,
    );
  }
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
    builder: (context, snapshot) => ComicCover(
      image: snapshot.hasError || !snapshot.hasData
          ? null
          : MemoryImage(snapshot.data!),
    ),
  );
}
