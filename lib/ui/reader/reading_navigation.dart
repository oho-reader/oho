import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/read_later_repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/reader/reader_chapters_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reading_session_view_model.dart';

/// Owns route lifetime; session preparation and persistence belong to the module.
class ReadingNavigation {
  const ReadingNavigation({this.history, this.readLater, this.log});
  final AppLog? log;
  final HistoryRepository? history;
  final ReadLaterRepository? readLater;

  Future<void> open(
    BuildContext context, {
    required ComicIdentity comic,
    ComicSummary? summary,
    required FutureOr<ChapterContent> Function(String chapterId) loadChapter,
    required ChapterDirectory chapterDirectory,
    String? explicitChapterId,
    int? explicitPageIndex,
    ReadingResumePolicy resumePolicy = ReadingResumePolicy.requireSavedChapter,
    Future<String?> Function(String chapterId, int direction)? adjacentChapter,
  }) async {
    if (!context.mounted) return;
    final model = ReadingSessionViewModel(
      comic: comic,
      log: log,
      summary: summary,
      loadChapter: loadChapter,
      directory: chapterDirectory,
      explicitChapterId: explicitChapterId,
      explicitPageIndex: explicitPageIndex,
      resumePolicy: resumePolicy,
      history: history,
      adjacentChapter: adjacentChapter,
      onSaveError: (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法保存阅读进度：$error')));
        }
      },
    );

    final route = MaterialPageRoute<void>(
      builder: (_) => _ReadingRoute(
        model: model,
        onReady: () async {
          try {
            await readLater?.delete([comic]);
          } catch (error, stack) {
            log?.error(
              'readLater',
              'Remove read-later item after opening failed',
              error: error,
              stack: stack,
              sourceId: comic.source,
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('无法从稍后再看移除：$error')));
            }
          }
        },
      ),
    );
    var pushed = false;
    try {
      final popped = Navigator.of(context).push<void>(route);
      pushed = true;
      await popped;
    } finally {
      await model.close(afterRemoval: pushed ? route.completed : null);
    }
  }
}

class _ReadingRoute extends StatefulWidget {
  const _ReadingRoute({required this.model, required this.onReady});
  final ReadingSessionViewModel model;
  final Future<void> Function() onReady;
  @override
  State<_ReadingRoute> createState() => _ReadingRouteState();
}

class _ReadingRouteState extends State<_ReadingRoute>
    with WidgetsBindingObserver {
  ReadingSessionViewModel get model => widget.model;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    model.addListener(_changed);
    unawaited(_loadInitial());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadInitial() async {
    await model.loadInitial();
    if (mounted && model.session != null) unawaited(widget.onReady());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(model.flush());
  }

  Future<void> _choose() async {
    if (model.switching) return;
    final id = await openReaderChapters(
      context,
      model.directory,
      model.session!.chapterId,
      comic: model.comic,
    );
    if (id != null && mounted) await _switch(() => model.switchTo(id));
  }

  Future<void> _switch(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换章节失败：$error')));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    model.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = model.session;
    if (session == null) {
      return Scaffold(
        appBar: AppBar(),
        body: model.error == null
            ? const Center(child: CircularProgressIndicator())
            : PageError(
                message: '加载章节失败：${model.error}',
                onRetry: _loadInitial,
              ),
      );
    }
    return ReaderPage(
      key: ValueKey(session),
      chapter: session.chapter,
      comic:
          model.summary ??
          ComicSummary(
            sourceId: model.comic.source,
            id: model.comic.id,
            title: model.comic.id,
          ),
      chapterId: session.chapterId,
      initialPosition: session.position,
      onPositionChanged: (position) => model.reportPosition(session, position),
      switchingChapter: model.switching,
      hasPreviousChapter: model.hasPrevious,
      hasNextChapter: model.hasNext,
      previousChapterTitle: model.previousTitle,
      nextChapterTitle: model.nextTitle,
      onChooseChapter: model.canChooseChapters ? _choose : null,
      onPreviousChapter: model.canSwitchAdjacent
          ? () => _switch(() => model.switchAdjacent(-1))
          : null,
      onNextChapter: model.canSwitchAdjacent
          ? () => _switch(() => model.switchAdjacent(1))
          : null,
    );
  }
}
