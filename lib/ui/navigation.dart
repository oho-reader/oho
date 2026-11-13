import 'package:oho/domain/source.dart';
import 'package:oho/ui/categories/list.dart';
import 'package:oho/ui/search/results.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/comics/chapter_directory.dart';
import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/repositories/read_later.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/reader/chapters.dart';
import 'package:oho/ui/reader/page.dart';
import 'package:oho/ui/reader/session_view_model.dart';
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
    final model = ReadingSessionViewModel(
      comic: comic,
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
          } catch (error) {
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

Future<void> openComicItem(
  BuildContext context,
  WidgetRef ref,
  ComicSummary comic,
  ComicDisplayEntry item,
) async {
  if (item.action == 'none') return;
  try {
    final target = item.target;
    if (item.action == 'list' && target != null) {
      final catalog = await ref.read(categoryCatalogProvider.future);
      final source = catalog?.entries
          .where((entry) => entry.id == comic.sourceId)
          .firstOrNull;
      if (source == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CategoryListPage(
            entry: CategoryEntry(source, item.text!, target),
          ),
        ),
      );
      return;
    }
    final query = item.query;
    if (item.action != 'search' || query == null || query.trim().isEmpty) {
      return;
    }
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
