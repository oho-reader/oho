import 'package:oho/app/providers.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/ui/core/comics/list/item.dart';

final comicAnnotationsProvider = Provider<ComicAnnotations>(
  (ref) {
    final favorites = ref.watch(favoritesSnapshotProvider);
    final history = ref.watch(historyEntriesProvider);
    final settings = ref.watch(comicCardPreferencesProvider);
    final local = ref.watch(localComicsProvider);
    final downloaded = ref.watch(downloadedChaptersProvider);
    final sources = ref.watch(sourceCatalogProvider);
    sources?.addListener(ref.invalidateSelf);
    ref.onDispose(() => sources?.removeListener(ref.invalidateSelf));
    settings.addListener(ref.invalidateSelf);
    ref.onDispose(() => settings.removeListener(ref.invalidateSelf));
    return ComicAnnotations(
      localIds: local.asData?.value.map((c) => c.id).toSet(),
      installedSourceIds:
          sources?.installed.map((s) => s.manifest.id).toSet() ?? {},
      offlineKeys: {
        for (final c in downloaded.asData?.value ?? []) c.comic.identity.key,
      },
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
    localComicsProvider,
    sourceCatalogProvider,
    downloadedChaptersProvider,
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
    this.localIds,
    this.installedSourceIds,
    this.offlineKeys = const {},
  });
  final FavoritesSnapshot favorites;
  final List<HistoryEntry> history;
  final bool loading;
  final bool showFavoriteBadge;
  final bool showProgressBadge;
  final Object? error;
  final Set<String>? localIds;
  final Set<String>? installedSourceIds;
  final Set<String> offlineKeys;

  String? availability(ComicIdentity? comic) {
    if (comic == null) return null;
    if (comic.source == 'local') {
      return localIds != null && !localIds!.contains(comic.id)
          ? '本地文件缺失'
          : null;
    }
    if (installedSourceIds != null &&
        !installedSourceIds!.contains(comic.source)) {
      return offlineKeys.contains(comic.key) ? '源未安装，可离线阅读' : '源未安装';
    }
    return null;
  }

  String? _footer(ComicListEntry entry) => availability(entry.identity) == null
      ? entry.footer
      : [
          if (entry.footer?.isNotEmpty == true) entry.footer!,
          availability(entry.identity)!,
        ].join(' · ');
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
          footer: _footer(entry),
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
