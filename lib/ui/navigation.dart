import 'package:oho/domain/source.dart';
import 'package:oho/ui/categories/list.dart';
import 'package:oho/ui/search/results.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/comics/chapter_directory.dart';
import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/repositories/read_later.dart';
import 'package:oho/data/repositories/reading.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/reader/chapters.dart';
import 'package:oho/ui/reader/page.dart';
import 'package:oho/ui/settings/reader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/ui/comic_detail/page.dart';
import 'package:oho/ui/search/page.dart';

void openReaderSettings(BuildContext context) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const ReaderSettingsPage()));
}

/// Owns route lifetime; session preparation and persistence belong to the module.
class ReadingNavigation {
  const ReadingNavigation({this.history, this.readLater});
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
    final progressWriters = <ReadingProgress>[];
    Future<ReadingSession> prepare(String? id, {int? pageIndex}) async {
      final session = await ReadingSession.prepare(
        comic: comic,
        summary: summary,
        loadChapter: loadChapter,
        directory: chapterDirectory,
        explicitChapterId: id,
        explicitPageIndex: pageIndex,
        resumePolicy: resumePolicy,
        history: history,
        onSaveError: (error) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('无法保存阅读进度：$error')));
          }
        },
      );
      progressWriters.add(session.progress);
      return session;
    }

    final route = MaterialPageRoute<void>(
      builder: (_) => _ReadingRoute(
        comic: comic,
        loadInitial: () =>
            prepare(explicitChapterId, pageIndex: explicitPageIndex),
        prepare: prepare,
        onReady: () async {
          try {
            await readLater?.delete([comic]);
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('无法从稍后再看移除：$error')));
            }
          }
        },
        adjacent: summary?.readingMode == 'gallery' ? null : adjacentChapter,
        directory: summary?.readingMode == 'gallery' ? null : chapterDirectory,
      ),
    );
    final popped = Navigator.of(context).push<void>(route);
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
    required this.comic,
    required this.loadInitial,
    required this.prepare,
    required this.onReady,
    this.adjacent,
    this.directory,
  });
  final ComicIdentity comic;
  final ChapterDirectory? directory;
  final Future<ReadingSession> Function() loadInitial;
  final Future<void> Function() onReady;
  final Future<ReadingSession> Function(String id) prepare;
  final Future<String?> Function(String id, int direction)? adjacent;
  @override
  State<_ReadingRoute> createState() => _ReadingRouteState();
}

class _ReadingRouteState extends State<_ReadingRoute> {
  ReadingSession? _session;
  Object? _error;
  bool _switching = false;
  bool? _hasPrevious;
  bool? _hasNext;
  String? _previousTitle;
  String? _nextTitle;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    setState(() => _error = null);
    try {
      final session = await widget.loadInitial();
      if (!mounted) return;
      _replaceSession(session);
      unawaited(widget.onReady());
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _loadAdjacent() async {
    final adjacent = widget.adjacent;
    if (adjacent == null) return;
    final session = _session!;
    try {
      final ids = await Future.wait([
        adjacent(session.chapterId, -1),
        adjacent(session.chapterId, 1),
      ]);
      if (!mounted || _session != session) return;
      setState(() {
        _hasPrevious = ids[0] != null;
        _hasNext = ids[1] != null;
        final chapters = widget.directory?.items ?? const <ChapterInfo>[];
        _previousTitle = chapters
            .where((c) => c.id == ids[0])
            .firstOrNull
            ?.title;
        _nextTitle = chapters.where((c) => c.id == ids[1]).firstOrNull?.title;
      });
    } catch (_) {
      // The toolbar remains available to retry and report lookup errors.
    }
  }

  void _replaceSession(ReadingSession next) {
    setState(() {
      _session = next;
      _hasPrevious = _hasNext = null;
      _previousTitle = _nextTitle = null;
    });
    _loadAdjacent();
  }

  Future<void> _choose() async {
    if (_switching) return;
    final id = await openReaderChapters(
      context,
      widget.directory!,
      _session!.chapterId,
      comic: widget.comic,
    );
    if (id != null && mounted) await _switchTo(id);
  }

  Future<void> _switchTo(String id) async {
    if (_switching) return;
    setState(() => _switching = true);
    try {
      await _session!.progress.flush();
      final next = await widget.prepare(id);
      if (mounted) _replaceSession(next);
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
      final id = await widget.adjacent!(_session!.chapterId, direction);
      if (!mounted) return;
      if (id == null) return;
      await _session!.progress.flush();
      final next = await widget.prepare(id);
      if (!mounted) return;
      _replaceSession(next);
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
    _session?.progress.flush();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session == null) {
      return Scaffold(
        appBar: AppBar(),
        body: _error == null
            ? const Center(child: CircularProgressIndicator())
            : PageError(message: '加载章节失败：$_error', onRetry: _loadInitial),
      );
    }
    return ReaderPage(
      key: ValueKey(session),
      chapter: session.chapter,
      initialPosition: session.position,
      progress: session.progress,
      switchingChapter: _switching,
      hasPreviousChapter: _hasPrevious,
      hasNextChapter: _hasNext,
      previousChapterTitle: _previousTitle,
      nextChapterTitle: _nextTitle,
      onChooseChapter: widget.directory == null ? null : _choose,
      onPreviousChapter: widget.adjacent == null ? null : () => _switch(-1),
      onNextChapter: widget.adjacent == null ? null : () => _switch(1),
    );
  }
}

/// Presentation adapter for covers, navigation and user feedback.
class ComicNavigation {
  bool _opening = false;

  Future<void> open(
    BuildContext context,
    WidgetRef ref,
    ComicRepository? content,
    ComicIdentity identity, {
    String? title,
    ComicSummary? summary,
  }) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    final navigation = ReadingNavigation(
      history: ref.read(historyProvider),
      readLater: ref.read(readLaterProvider),
    );
    try {
      if (identity.source != 'local') {
        final resolved =
            summary ?? (await content?.detailsByIdentity(identity))?.summary;
        if (!context.mounted) return;
        await openComicDetail(
          context,
          resolved ??
              ComicSummary(
                sourceId: identity.source,
                id: identity.id,
                title: title ?? identity.id,
              ),
        );
        return;
      }
      final chapter = await content?.availableChapter(identity);
      if (!context.mounted) return;
      if (chapter == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('漫画内容不可用')));
        return;
      }
      await navigation.open(
        context,
        comic: identity,
        loadChapter: (id) => content.chapter(identity, id),
        summary: ComicSummary(
          sourceId: identity.source,
          id: identity.id,
          title: title ?? chapter.title,
        ),
        chapterDirectory: content!.directory(identity),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    } finally {
      _opening = false;
    }
  }
}

class MainPageActions extends StatelessWidget {
  const MainPageActions({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '搜索',
        icon: const Icon(Icons.search),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const SearchPage())),
      ),
      IconButton(
        tooltip: '设置',
        icon: const Icon(Icons.settings_outlined),
        onPressed: onOpenSettings,
      ),
    ],
  );
}

Future<void> openComicTag(
  BuildContext context,
  WidgetRef ref,
  ComicSummary comic,
  ComicTag tag,
) async {
  if (tag.isMetadata) return;
  try {
    final target = tag.listTarget;
    if (target != null) {
      final catalog = await ref.read(categoryCatalogProvider.future);
      final source = catalog?.entries
          .where((entry) => entry.id == comic.sourceId)
          .firstOrNull;
      if (source == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CategoryListPage(entry: CategoryEntry(source, tag.name, target)),
        ),
      );
      return;
    }
    final query = tag.searchQuery;
    if (query == null || query.trim().isEmpty) return;
    final search = await ref.read(searchCatalogProvider.future);
    if (search?.entries.any((s) => s.id == comic.sourceId) != true ||
        !context.mounted) {
      return;
    }
    search!.select(comic.sourceId);
    search.record(query);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchResultsPage(initialQuery: query),
      ),
    );
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('无法打开标签：$error')));
    }
  }
}
