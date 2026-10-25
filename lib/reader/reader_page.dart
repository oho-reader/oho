import 'package:flutter/material.dart';

import '../content/reading_chapter.dart';
import 'controls/toolbar.dart';
import 'loading/chapter_loader.dart';
import 'navigation/chapter_view.dart';
import 'navigation/mode.dart';

/// Composes the reading surface and controls for one temporary session.
class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.chapter,
    this.preloadAll = false,
    this.preloadPages = 3,
  });

  final ReadingChapter chapter;
  final bool preloadAll;
  final int preloadPages;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  ReadingMode _mode = ReadingMode.leftToRight;
  int _index = 0;
  bool _controlsVisible = true;
  late int _ahead;

  @override
  void initState() {
    super.initState();
    _ahead = widget.preloadPages;
  }

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter != widget.chapter) {
      _index = 0;
      _mode = ReadingMode.leftToRight;
      _controlsVisible = true;
      _ahead = widget.preloadPages;
    } else if (oldWidget.preloadPages != widget.preloadPages) {
      _ahead = widget.preloadPages;
    }
  }

  @override
  Widget build(BuildContext context) {
    final chapter = widget.chapter;
    if (chapter.pageCount <= 0) {
      return Scaffold(
        appBar: AppBar(title: Text(chapter.title)),
        body: const Center(child: Text('本章没有可读取的图片')),
      );
    }
    return ChapterLoader(
      chapter: chapter,
      eager: widget.preloadAll,
      ahead: _ahead,
      index: _index,
      builder: (context, cache) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: SafeArea(
                child: ChapterView(
                  cache: cache,
                  mode: _mode,
                  pageIndex: _index,
                  onPageChanged: (index) => setState(() => _index = index),
                  onToggleControls: () =>
                      setState(() => _controlsVisible = !_controlsVisible),
                ),
              ),
            ),
            if (_controlsVisible)
              Positioned.fill(
                child: Toolbar(
                  title: chapter.title,
                  pageIndex: _index,
                  pageCount: chapter.pageCount,
                  mode: _mode,
                  onModeChanged: (mode) => setState(() => _mode = mode),
                  onSeek: (index) => setState(() => _index = index),
                  preloadPages: widget.preloadAll ? null : _ahead,
                  onPreloadChanged: (count) => setState(() => _ahead = count),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
