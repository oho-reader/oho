import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/reader/reading_navigation.dart';

/// Owns favorite opening interactions, not reading session state.
class FavoriteNavigation {
  bool _opening = false;

  Future<void> open(
    BuildContext context,
    WidgetRef ref,
    ComicSummary comic, {
    bool showActions = false,
    Offset? position,
  }) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    final log = ref.read(appLogProvider);
    try {
      final local = comic.sourceId == 'local';
      final downloads = ref.read(downloadRepositoryProvider);
      final hasDownloads =
          downloads?.forComic(comic.identity).isNotEmpty == true;
      var action = local
          ? FavoriteOpenAction.offline
          : showActions
          ? FavoriteOpenAction.menu
          : (await ref.read(favoritePreferencesProvider.future)).openAction;
      if (!context.mounted) return;
      if (showActions ||
          action == FavoriteOpenAction.menu ||
          (action == FavoriteOpenAction.offline && !local && !hasDownloads)) {
        final actions = [
          if (!local) FavoriteOpenAction.details,
          FavoriteOpenAction.read,
          if (!local) FavoriteOpenAction.offline,
        ];
        bool enabled(FavoriteOpenAction value) =>
            value != FavoriteOpenAction.offline || hasDownloads;
        final FavoriteOpenAction? selected;
        if (position != null) {
          selected = await showMenu<FavoriteOpenAction>(
            context: context,
            position: RelativeRect.fromRect(
              position & Size.zero,
              Offset.zero & MediaQuery.sizeOf(context),
            ),
            items: [
              for (final value in actions)
                PopupMenuItem(
                  value: value,
                  enabled: enabled(value),
                  child: Text(value.label),
                ),
            ],
          );
        } else {
          selected = await showDialog<FavoriteOpenAction>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(comic.title),
              children: [
                for (final value in actions)
                  ListTile(
                    title: Text(value.label),
                    enabled: enabled(value),
                    onTap: () => Navigator.pop(context, value),
                  ),
              ],
            ),
          );
        }
        if (!context.mounted || selected == null) return;
        action = selected;
      }
      if (action == FavoriteOpenAction.details) {
        await openComicDetail(context, comic);
        return;
      }
      final catalog = ref.read(comicRepositoryProvider);
      final offline = !local && action == FavoriteOpenAction.offline;
      final directory = offline
          ? downloads!.directory(comic.identity)
          : catalog.directory(
              comic.identity,
              gallery: comic.readingMode == 'gallery',
            );
      await ReadingNavigation(
        log: log,
        history: ref.read(historyRepositoryProvider),
        readLater: ref.read(readLaterRepositoryProvider),
      ).open(
        context,
        comic: comic.identity,
        summary: comic,
        chapterDirectory: directory,
        adjacentChapter: directory.adjacent,
        resumePolicy: local || offline
            ? ReadingResumePolicy.firstAvailableChapter
            : ReadingResumePolicy.requireSavedChapter,
        loadChapter: offline
            ? (id) => downloads!.chapter(comic.identity, id)
            : (id) => catalog.chapter(comic.identity, id),
      );
    } catch (error, stack) {
      log.error(
        'reader',
        'Open favorite failed',
        error: error,
        stack: stack,
        sourceId: comic.sourceId,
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
