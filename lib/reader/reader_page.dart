import 'package:flutter/material.dart';

import '../content/reading_chapter.dart';
import '../content/reading_position.dart';
import '../preferences/reader/preferences.dart';
import '../preferences/reader/settings_page.dart';
import 'controls/toolbar.dart';
import 'loading/chapter_loader.dart';
import 'navigation/chapter_view.dart';
import 'progress.dart';

/// Composes a temporary reading session with application-wide preferences.
class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.chapter,
    required this.preferences,
    this.preloadAll = false,
    this.initialPosition = const ReadingPosition(),
    this.progress,
  });

  final ReadingChapter chapter;
  final ReaderPreferences preferences;
  final bool preloadAll;
  final ReadingPosition initialPosition;

  /// Optional save protocol belonging to this chapter, not to the viewport.
  final ReadingProgress? progress;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> with WidgetsBindingObserver {
  late int _index;
  double _pageOffset = 0;
  bool _controlsVisible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  void _restore() {
    _index = widget.chapter.pageCount <= 0
        ? 0
        : widget.initialPosition.pageIndex.clamp(
            0,
            widget.chapter.pageCount - 1,
          );
    final offset = widget.initialPosition.pageOffset;
    _pageOffset = offset.isFinite ? offset.clamp(0.0, 1.0) : 0;
  }

  void _onPosition(ReadingPosition position) {
    _pageOffset = position.pageOffset;
    widget.progress?.report(position);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) widget.progress?.flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.progress?.flush();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter != widget.chapter ||
        oldWidget.progress != widget.progress) {
      oldWidget.progress?.flush();
    }
    if (oldWidget.chapter != widget.chapter) {
      _restore();
      _controlsVisible = true;
    }
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReaderSettingsPage(preferences: widget.preferences),
      ),
    );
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
    return ListenableBuilder(
      listenable: widget.preferences,
      builder: (context, _) {
        final settings = widget.preferences.settings;
        return ChapterLoader(
          chapter: chapter,
          eager: widget.preloadAll,
          ahead: settings.preloadPages,
          index: _index,
          builder: (context, cache) => Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                Positioned.fill(
                  child: SafeArea(
                    child: ChapterView(
                      cache: cache,
                      mode: settings.mode,
                      pageIndex: _index,
                      pageOffset: _pageOffset,
                      onPositionChanged: _onPosition,
                      onPageChanged: (index) => setState(() {
                        _index = index;
                        _pageOffset = 0;
                      }),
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
                      mode: settings.mode,
                      onOpenSettings: _openSettings,
                      onSeek: (index) => setState(() {
                        _index = index;
                        _pageOffset = 0;
                      }),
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
