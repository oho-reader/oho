import 'package:oho/domain/source.dart';
import 'package:oho/ui/categories/category_list_page.dart';
import 'package:oho/ui/search/search_results_page.dart';

import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/ui/reader/reading_navigation.dart';
import 'package:oho/ui/settings/reader_settings_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/search/search_page.dart';

void openReaderSettings(BuildContext context) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const ReaderSettingsPage()));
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
    final log = ref.read(appLogProvider);
    final navigation = ReadingNavigation(
      log: log,
      history: ref.read(historyRepositoryProvider),
      readLater: ref.read(readLaterRepositoryProvider),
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
    } catch (error, stack) {
      log.failure(
        'navigation',
        'Open comic failed',
        error,
        stack,
        sourceId: identity.source,
      );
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
  final log = ref.read(appLogProvider);
  try {
    final target = item.target;
    if (item.action == 'list' && target != null) {
      final catalog = await ref.read(categoryRepositoryProvider.future);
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
    final search = await ref.read(searchRepositoryProvider.future);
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
  } catch (error, stack) {
    log.failure(
      'navigation',
      'Open comic tag failed',
      error,
      stack,
      sourceId: comic.sourceId,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('无法打开标签：$error')));
    }
  }
}
