import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/home.dart';
import '../shared/comic_cover.dart';
import 'home_controller.dart';

enum HomeDestination { search, history, readLater, downloads, localComics }

class HomePage extends ConsumerWidget {
  const HomePage({super.key, required this.onOpen});

  final ValueChanged<HomeDestination> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homeSettingsModelProvider);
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
                TextField(
                  readOnly: true,
                  showCursor: false,
                  enableInteractiveSelection: false,
                  onTap: () => onOpen(HomeDestination.search),
                  decoration: InputDecoration(
                    hintText: '搜索漫画',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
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
                                HomeCard.downloads => Icons.download_outlined,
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
        height: 112,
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
                  width: 84,
                  height: 112,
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
