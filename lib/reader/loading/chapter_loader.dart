import 'package:flutter/material.dart';

import '../../content/reading_chapter.dart';
import 'chapter_cache.dart';

/// Owns the cache for exactly one reading session and gates eager reading until
/// the whole chapter is decoded. Viewport rebuilds never restart preparation.
class ChapterLoader extends StatefulWidget {
  const ChapterLoader({
    super.key,
    required this.chapter,
    required this.eager,
    required this.ahead,
    required this.index,
    required this.builder,
  });

  final ReadingChapter chapter;
  final bool eager;
  final int ahead;
  final int index;
  final Widget Function(BuildContext context, ChapterCache cache) builder;

  @override
  State<ChapterLoader> createState() => _ChapterLoaderState();
}

class _ChapterLoaderState extends State<ChapterLoader> {
  late ChapterCache _cache;
  Future<void>? _ready;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _cache = ChapterCache(widget.chapter, ahead: widget.ahead);
    _ready = widget.eager ? _cache.prepare() : null;
    if (!widget.eager) _cache.focus(widget.index);
  }

  @override
  void didUpdateWidget(ChapterLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter != widget.chapter) {
      _cache.dispose();
      _start();
      return;
    }
    if (widget.eager && !oldWidget.eager) _ready = _cache.prepare();
    if (!widget.eager &&
        (oldWidget.index != widget.index || oldWidget.ahead != widget.ahead)) {
      _cache.setAhead(widget.ahead, from: widget.index);
    }
  }

  @override
  void dispose() {
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.eager) return widget.builder(context, _cache);
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          return widget.builder(context, _cache);
        }
        return Scaffold(
          appBar: AppBar(title: Text(widget.chapter.title)),
          body: ListenableBuilder(
            listenable: _cache,
            builder: (context, child) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    value: _cache.pageCount == 0
                        ? 1
                        : _cache.completed / _cache.pageCount,
                  ),
                  const SizedBox(height: 20),
                  Text('正在准备漫画 ${_cache.completed} / ${_cache.pageCount}'),
                  const SizedBox(height: 8),
                  const Text('整章图片准备完成后开始阅读'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
