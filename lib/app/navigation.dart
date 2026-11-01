import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/comics/comics.dart';
import '../models/history/history.dart';
import '../services/reader/reader.dart';
import '../models/read_later/read_later.dart';
import '../ui/reader/chapter_dialog.dart';
import '../ui/reader/reader_page.dart';
import '../ui/reader/reader_settings_page.dart';

void openReaderSettings(BuildContext context) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const ReaderSettingsPage()));
}

/// Owns route lifetime; session preparation and persistence belong to the module.
class ReadingNavigation {
  const ReadingNavigation({this.history, this.readLater});
  final History? history;
  final ReadLater? readLater;

  Future<void> open(
    BuildContext context, {
    required ComicIdentity comic,
    ComicSummary? summary,
    required FutureOr<ReadingChapter> Function(String chapterId) loadChapter,
    required ComicDirectoryService chapterDirectory,
    String? explicitChapterId,
    int? explicitPageIndex,
    ReadingResumePolicy resumePolicy = ReadingResumePolicy.requireSavedChapter,
    Future<String?> Function(String chapterId, int direction)? adjacentChapter,
  }) async {
    final session = await ReadingSession.prepare(
      comic: comic,
      summary: summary,
      loadChapter: loadChapter,
      directory: chapterDirectory,
      explicitChapterId: explicitChapterId,
      explicitPageIndex: explicitPageIndex,
      resumePolicy: resumePolicy,
      history: history,
      onSaveError: (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法保存阅读进度：$error')));
        }
      },
    );
    if (!context.mounted) return;
    final progressWriters = <ReadingProgress>[session.progress];
    final route = MaterialPageRoute<void>(
      builder: (_) => _ReadingRoute(
        initial: session,
        prepare: (id) async {
          final next = await ReadingSession.prepare(
            comic: comic,
            summary: summary,
            loadChapter: loadChapter,
            directory: chapterDirectory,
            explicitChapterId: id,
            resumePolicy: resumePolicy,
            history: history,
            onSaveError: (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('无法保存阅读进度：$error')));
              }
            },
          );
          progressWriters.add(next.progress);
          return next;
        },
        adjacent: summary?.readingMode == 'gallery' ? null : adjacentChapter,
        directory: summary?.readingMode == 'gallery' ? null : chapterDirectory,
      ),
    );
    final popped = Navigator.of(context).push<void>(route);
    try {
      await readLater?.delete([comic]);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法从稍后再看移除：$error')));
      }
    }
    await popped;
    await route.completed;
    // Disposal flushes the last debounced position after the exit animation.
    for (final progress in progressWriters) {
      await progress.flush();
    }
  }
}

class _ReadingRoute extends StatefulWidget {
  const _ReadingRoute({
    required this.initial,
    required this.prepare,
    this.adjacent,
    this.directory,
  });
  final ComicDirectoryService? directory;
  final ReadingSession initial;
  final Future<ReadingSession> Function(String id) prepare;
  final Future<String?> Function(String id, int direction)? adjacent;
  @override
  State<_ReadingRoute> createState() => _ReadingRouteState();
}

class _ReadingRouteState extends State<_ReadingRoute> {
  late ReadingSession _session = widget.initial;
  bool _switching = false;

  Future<void> _choose() async {
    if (_switching) return;
    final id = await showReaderChapters(
      context,
      widget.directory!,
      _session.chapterId,
    );
    if (id != null && mounted) await _switchTo(id);
  }

  Future<void> _switchTo(String id) async {
    if (_switching) return;
    setState(() => _switching = true);
    try {
      await _session.progress.flush();
      final next = await widget.prepare(id);
      if (mounted) setState(() => _session = next);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换章节失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _switch(int direction) async {
    if (_switching) return;
    setState(() => _switching = true);
    try {
      final id = await widget.adjacent!(_session.chapterId, direction);
      if (!mounted) return;
      if (id == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(direction < 0 ? '已经是第一章' : '已经是最后一章')),
        );
        return;
      }
      await _session.progress.flush();
      final next = await widget.prepare(id);
      if (!mounted) return;
      if (mounted) setState(() => _session = next);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换章节失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  void dispose() {
    _session.progress.flush();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReaderPage(
    key: ValueKey(_session),
    chapter: _session.chapter,
    initialPosition: _session.position,
    progress: _session.progress,
    switchingChapter: _switching,
    onChooseChapter: widget.directory == null ? null : _choose,
    onPreviousChapter: widget.adjacent == null ? null : () => _switch(-1),
    onNextChapter: widget.adjacent == null ? null : () => _switch(1),
  );
}
