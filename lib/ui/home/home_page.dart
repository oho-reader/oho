import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/image_favorites/favorite_image.dart';
import 'package:oho/ui/image_favorites/favorite_image_viewer.dart';
import 'package:oho/ui/image_favorites/image_favorites_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/downloads/downloads_page.dart';
import 'package:oho/ui/downloads/download_progress.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/reader/reading_navigation.dart';
import 'package:oho/ui/downloads/downloads_view_model.dart';
import 'package:oho/ui/local/import_comics_button.dart';
import 'package:oho/domain/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';

List<ComicSummary> _preview(Iterable<ComicSummary> comics) {
  final seen = <String>{};
  return comics
      .where((comic) => seen.add(comic.identity.key))
      .take(10)
      .toList();
}

final homePreviewProvider = StreamProvider.autoDispose
    .family<List<ComicSummary>, HomeCard>((ref, card) {
      switch (card) {
        case HomeCard.following:
          return ref
                  .watch(followingRepositoryProvider)
                  ?.watch()
                  .map(
                    (entries) => _preview(entries.map((entry) => entry.comic)),
                  ) ??
              Stream.value(const []);
        case HomeCard.imageFavorites:
          return Stream.value(const []);
        case HomeCard.history:
          return ref
                  .watch(historyRepositoryProvider)
                  ?.watch()
                  .map(
                    (entries) =>
                        _preview(entries.map((entry) => entry.summary)),
                  ) ??
              Stream.value(const []);
        case HomeCard.readLater:
          return ref
                  .watch(readLaterRepositoryProvider)
                  ?.watch()
                  .map(_preview) ??
              Stream.value(const []);
        case HomeCard.localComics:
          final downloaded = ref
              .watch(downloadedChaptersProvider)
              .asData
              ?.value;
          final local = ref.watch(localComicsProvider).asData?.value;
          return Stream.value(
            _preview([
              for (final chapter in downloaded ?? []) chapter.comic,
              for (final comic in local ?? []) comic.summary,
            ]),
          );
      }
    });

enum HomeDestination {
  history,
  readLater,
  localComics,
  imageFavorites,
  following,
}

class HomePage extends ConsumerWidget {
  const HomePage({super.key, required this.onOpen});

  final ValueChanged<HomeDestination> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homePreferencesProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final cards = settings.order.where(settings.isVisible).toList();
        if (cards.isEmpty) return const SizedBox.expand();
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final card in cards)
                  Padding(
                    key: ValueKey(card),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card.outlined(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: () => onOpen(
                              HomeDestination.values.byName(card.name),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  leading: Icon(switch (card) {
                                    HomeCard.following =>
                                      Icons.notifications_none,
                                    HomeCard.imageFavorites =>
                                      Icons.collections_outlined,
                                    HomeCard.history => Icons.history_outlined,
                                    HomeCard.readLater =>
                                      Icons.watch_later_outlined,
                                    HomeCard.localComics =>
                                      Icons.folder_outlined,
                                  }),
                                  title: card == HomeCard.localComics
                                      ? const _LocalCardTitle()
                                      : Text(card.label),
                                  trailing: const Icon(Icons.chevron_right),
                                ),
                                if (settings.showsThumbnails(card))
                                  card == HomeCard.imageFavorites
                                      ? const _ImageFavoritesPreview()
                                      : _CardPreview(card: card),
                              ],
                            ),
                          ),
                          if (card == HomeCard.localComics)
                            const _LocalCardActions(),
                        ],
                      ),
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

class _ImageFavoritesPreview extends ConsumerWidget {
  const _ImageFavoritesPreview();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(imageFavoritesProvider);
    return result.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: LinearProgressIndicator(),
      ),
      error: (_, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: TextButton(
          onPressed: () => ref.invalidate(imageFavoritesProvider),
          child: const Text('加载失败，重试'),
        ),
      ),
      data: (items) => items.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                height: 128,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length.clamp(0, 10),
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => InkWell(
                    onTap: () => openFavoriteImage(context, items, index),
                    child: SizedBox(
                      width: 96,
                      child: FavoriteImage(
                        value: items[index],
                        fit: BoxFit.cover,
                        thumbnail: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _LocalCardTitle extends ConsumerWidget {
  const _LocalCardTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloaded = ref.watch(downloadedChaptersProvider).asData?.value;
    final imported = ref.watch(localComicsProvider).asData?.value;
    final keys = {
      for (final chapter in downloaded ?? []) chapter.comic.identity.key,
      for (final comic in imported ?? []) comic.summary.identity.key,
    };
    return Row(
      children: [
        const Flexible(child: Text('本地')),
        const SizedBox(width: 8),
        Container(
          constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(5),
          ),
          alignment: Alignment.center,
          child: Text(
            '${keys.length}',
            style: DefaultTextStyle.of(context).style.copyWith(
              color: Theme.of(context).colorScheme.onSecondaryContainer,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1,
            ),
          ),
        ),
      ],
    );
  }
}

class _LocalCardActions extends ConsumerWidget {
  const _LocalCardActions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsViewModelProvider(null));
    return ListenableBuilder(
      listenable: downloads ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final tasks = downloads?.tasks ?? const <DownloadTask>[];
        final progress = DownloadProgress(tasks);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (tasks.isNotEmpty)
                Flexible(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const DownloadsPage()),
                    ),
                    icon: DownloadProgressIcon(progress: progress),
                    label: Text(
                      '${tasks.length} 个任务',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 12),
              const ImportComicsButton(),
            ],
          ),
        );
      },
    );
  }
}

class _CardPreview extends ConsumerStatefulWidget {
  const _CardPreview({required this.card});
  final HomeCard card;

  @override
  ConsumerState<_CardPreview> createState() => _CardPreviewState();
}

class _CardPreviewState extends ConsumerState<_CardPreview> {
  final _navigation = ComicNavigation();
  bool _opening = false;

  Future<void> _openLocal(ComicSummary comic) async {
    if (_opening) return;
    _opening = true;
    final log = ref.read(appLogProvider);
    try {
      final content = ref.read(comicRepositoryProvider);
      final downloads = ref.read(downloadRepositoryProvider);
      final imported = comic.sourceId == 'local';
      if (!imported && downloads == null) {
        throw StateError('漫画内容不可用');
      }
      final directory = imported
          ? content.directory(comic.identity)
          : downloads!.directory(comic.identity);
      await ReadingNavigation(
        log: log,
        history: ref.read(historyRepositoryProvider),
        readLater: ref.read(readLaterRepositoryProvider),
      ).open(
        context,
        comic: comic.identity,
        summary: comic,
        resumePolicy: ReadingResumePolicy.firstAvailableChapter,
        chapterDirectory: directory,
        loadChapter: (id) => imported
            ? content.chapter(comic.identity, id)
            : downloads!.chapter(comic.identity, id),
        adjacentChapter: directory.adjacent,
      );
    } catch (error, stack) {
      log.error(
        'reader',
        'Open home comic failed',
        error: error,
        stack: stack,
        sourceId: comic.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final comics =
        ref.watch(homePreviewProvider(card)).asData?.value ?? const [];
    if (comics.isEmpty) return const SizedBox.shrink();
    final content = ref.watch(comicRepositoryProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        card == HomeCard.localComics ? 4 : 12,
      ),
      child: SizedBox(
        height: 128,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: comics.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final comic = comics[index];
            return Tooltip(
              message: comic.title,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => card == HomeCard.localComics
                    ? _openLocal(comic)
                    : _navigation.open(
                        context,
                        ref,
                        content,
                        comic.identity,
                        title: comic.title,
                        summary: comic,
                      ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 96,
                    height: 128,
                    child: ComicThumbnail(
                      key: ValueKey(comic.identity.key),
                      content: content,
                      summary: comic,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
