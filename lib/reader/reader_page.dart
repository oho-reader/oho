import 'package:flutter/material.dart';

import '../content/reading_chapter.dart';
import '../preferences/reader/preferences.dart';
import '../preferences/reader/settings_page.dart';
import 'controls/toolbar.dart';
import 'loading/chapter_loader.dart';
import 'navigation/chapter_view.dart';

/// Composes a temporary reading session with application-wide preferences.
class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.chapter,
    required this.preferences,
    this.preloadAll = false,
  });

  final ReadingChapter chapter;
  final ReaderPreferences preferences;
  final bool preloadAll;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  int _index = 0;
  bool _controlsVisible = true;

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter != widget.chapter) {
      _index = 0;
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
                      mode: settings.mode,
                      onOpenSettings: _openSettings,
                      onSeek: (index) => setState(() => _index = index),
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
