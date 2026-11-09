import 'package:oho/ui/core/comics/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/downloads/page.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/downloads/view_model.dart';
import 'package:oho/ui/local/import_button.dart';
import 'package:oho/domain/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/cover.dart';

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
        case HomeCard.history:
          return ref
                  .watch(historyProvider)
                  ?.watch()
                  .map(
                    (entries) =>
                        _preview(entries.map((entry) => entry.summary)),
                  ) ??
              Stream.value(const []);
        case HomeCard.readLater:
          return ref.watch(readLaterProvider)?.watch().map(_preview) ??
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

enum HomeDestination { history, readLater, localComics }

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
                                    horizontal: 20,
                                    vertical: 4,
                                  ),
                                  leading: Icon(switch (card) {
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
                                  _CardPreview(card: card),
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
        final downloading = tasks.any(
          (task) => task.state == DownloadState.downloading,
        );
        final failed = tasks.any((task) => task.state == DownloadState.failed);
        final paused = tasks.any((task) => task.state == DownloadState.paused);
        final total = tasks.fold(
          0,
          (sum, task) => sum + task.content.pageCount,
        );
        final completed = tasks.fold(0, (sum, task) => sum + task.completed);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (tasks.isNotEmpty)
                Flexible(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const DownloadsPage()),
                    ),
                    icon: downloading
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              value: total > 0
                                  ? (completed / total).clamp(0.0, 1.0)
                                  : null,
                              strokeWidth: 2,
                              semanticsLabel: '下载进度',
                            ),
                          )
                        : Icon(
                            failed
                                ? Icons.error_outline
                                : paused
                                ? Icons.pause_circle_outline
                                : Icons.download_outlined,
                            size: 18,
                          ),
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
    try {
      final content = ref.read(comicsProvider);
      final downloads = ref.read(downloadsProvider);
      final imported = comic.sourceId == 'local';
      if (!imported && downloads == null) {
        throw StateError('漫画内容不可用');
      }
      final directory = imported
          ? content.directory(comic.identity)
          : downloads!.directory(comic.identity);
      await ReadingNavigation(
        history: ref.read(historyProvider),
        readLater: ref.read(readLaterProvider),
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
    } catch (error) {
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
    final content = ref.watch(comicsProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        card == HomeCard.localComics ? 4 : 16,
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
