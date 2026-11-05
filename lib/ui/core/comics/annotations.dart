import 'package:oho/app/providers.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/ui/core/comics/list/item.dart';

final comicAnnotationsProvider = Provider<ComicAnnotations>(
  (ref) {
    final favorites = ref.watch(favoritesSnapshotProvider);
    final history = ref.watch(historyEntriesProvider);
    final settings = ref.watch(comicCardPreferencesProvider);
    settings.addListener(ref.invalidateSelf);
    ref.onDispose(() => settings.removeListener(ref.invalidateSelf));
    return ComicAnnotations(
      showFavoriteBadge: settings.showFavoriteBadge,
      showProgressBadge: settings.showProgressBadge,
      favorites: favorites.asData?.value ?? const FavoritesSnapshot(),
      history: history.asData?.value ?? const [],
      loading: favorites.isLoading || history.isLoading,
      error: favorites.error ?? history.error,
    );
  },
  dependencies: [
    favoritesSnapshotProvider,
    historyEntriesProvider,
    comicCardPreferencesProvider,
  ],
);

class ComicAnnotations {
  ComicAnnotations({
    required this.favorites,
    required this.history,
    required this.loading,
    this.showFavoriteBadge = true,
    this.showProgressBadge = true,
    this.error,
  });
  final FavoritesSnapshot favorites;
  final List<HistoryEntry> history;
  final bool loading;
  final bool showFavoriteBadge;
  final bool showProgressBadge;
  final Object? error;
  late final _progress = {
    for (final entry in history) entry.identity.key: entry,
  };
  List<ComicListEntry> decorate(List<ComicListEntry> entries) {
    return [
      for (final entry in entries)
        ComicListEntry(
          id: entry.id,
          identity: entry.identity,
          title: entry.title,
          summary: entry.summary,
          cover: entry.cover,
          onOpen: entry.onOpen,
          footer: entry.footer,
          badge: entry.badge,
          useSourceMetadata: entry.useSourceMetadata,
          showSubtitle: entry.showSubtitle,
          showTags: entry.showTags,
          chapters: entry.chapters,
          isFavorite:
              showFavoriteBadge &&
              entry.identity != null &&
              favorites.contains(entry.identity!),
          coverLabel: showProgressBadge
              ? _progress[entry.identity?.key]?.progressLabel ??
                    entry.coverLabel
              : entry.coverLabel,
        ),
    ];
  }
}
