import 'package:oho/ui/core/comics/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/cover.dart';

List<ComicSummary> _preview(Iterable<ComicSummary> comics) {
  final seen = <String>{};
  return comics.where((comic) => seen.add(comic.identity.key)).take(6).toList();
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
                      child: InkWell(
                        onTap: () =>
                            onOpen(HomeDestination.values.byName(card.name)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 12,
                              ),
                              leading: Icon(switch (card) {
                                HomeCard.history => Icons.history_outlined,
                                HomeCard.readLater => Icons.bookmark_border,
                                HomeCard.localComics => Icons.folder_outlined,
                              }),
                              title: Text(card.label),
                              trailing: const Icon(Icons.chevron_right),
                            ),
                            if (settings.showsThumbnails(card))
                              _CardPreview(card: card),
                          ],
                        ),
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

class _CardPreview extends ConsumerWidget {
  const _CardPreview({required this.card});
  final HomeCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comics =
        ref.watch(homePreviewProvider(card)).asData?.value ?? const [];
    if (comics.isEmpty) return const SizedBox.shrink();
    final content = ref.watch(comicsProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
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
            );
          },
        ),
      ),
    );
  }
}
