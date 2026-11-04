import 'dart:convert';

import 'package:oho/domain/comic.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/pagination.dart';

class FavoriteItem {
  const FavoriteItem(this.identity, this.title, {this.summary});
  final ComicIdentity identity;
  final String title;
  final ComicSummary? summary;
}

// Immutable business values, independent of Drift-generated row types.
typedef FavoriteList = ({int id, String name});
typedef FavoriteMembership = ({
  int listId,
  String source,
  String comicId,
  int addedAt,
});
typedef FavoriteComic = ({
  String source,
  String comicId,
  String title,
  int addedAt,
});

extension FavoriteComicIdentity on FavoriteComic {
  ComicIdentity get identity => ComicIdentity(source, comicId);
}

class FavoritesSnapshot {
  const FavoritesSnapshot({
    this.lists = const [],
    this.comics = const [],
    this.memberships = const [],
    this.lastVisitedListId,
    this.summaries = const {},
    this.customOrders = const {},
  });

  final List<FavoriteList> lists;
  final List<FavoriteComic> comics;
  final List<FavoriteMembership> memberships;
  final int? lastVisitedListId;
  final Map<String, ComicSummary> summaries;
  final Map<int, List<String>> customOrders;

  ComicSummary summary(FavoriteComic comic) =>
      summaries[comic.identity.key] ??
      ComicSummary(
        sourceId: comic.source,
        id: comic.comicId,
        title: comic.title,
      );

  bool contains(ComicIdentity comic) =>
      comics.any((entry) => entry.identity.key == comic.key);

  List<FavoriteComic> inList(int? listId) {
    if (listId == null) return comics;
    final order = {
      for (final member in memberships.where((m) => m.listId == listId))
        ComicIdentity(member.source, member.comicId).key: member.addedAt,
    };
    return comics
        .where((comic) => order.containsKey(comic.identity.key))
        .toList()
      ..sort(
        (a, b) => order[b.identity.key]!.compareTo(order[a.identity.key]!),
      );
  }
}

enum FavoriteReadState {
  completed('读完'),
  unfinished('未读完'),
  unread('没读');

  const FavoriteReadState(this.label);
  final String label;
}

enum FavoriteSort {
  custom('自定义'),
  titleAscending('名称升序'),
  titleDescending('名称降序'),
  newest('最新优先'),
  oldest('最早优先'),
  author('作者');

  const FavoriteSort(this.label);
  final String label;
}

class FavoriteViewSettings {
  const FavoriteViewSettings({
    this.states = const {...FavoriteReadState.values},
    this.sort = FavoriteSort.custom,
  });
  final Set<FavoriteReadState> states;
  final FavoriteSort sort;

  bool includes(HistoryEntry? history) => states.contains(
    history == null
        ? FavoriteReadState.unread
        : history.completed
        ? FavoriteReadState.completed
        : FavoriteReadState.unfinished,
  );

  FavoriteViewSettings copyWith({
    Set<FavoriteReadState>? states,
    FavoriteSort? sort,
  }) => FavoriteViewSettings(
    states: states ?? this.states,
    sort: sort ?? this.sort,
  );

  String encode() => jsonEncode({
    'states': states.map((s) => s.name).toList(),
    'sort': sort.name,
  });
  factory FavoriteViewSettings.decode(String? value) {
    if (value == null) return const FavoriteViewSettings();
    final data = jsonDecode(value) as Map;
    return FavoriteViewSettings(
      states: data['states'] == null
          ? {...FavoriteReadState.values}
          : {
              for (final name in data['states'] as List)
                ...FavoriteReadState.values.where((s) => s.name == name),
            },
      sort:
          FavoriteSort.values
              .where((s) => s.name == data['sort'])
              .firstOrNull ??
          FavoriteSort.custom,
    );
  }
}

/// null is unknown, independently for membership and folder assignment.
class NetworkFavoriteState {
  const NetworkFavoriteState(this.comicId, this.isFavorited, this.folderIds);
  final String comicId;
  final bool? isFavorited;
  final List<String>? folderIds;
}

class NetworkFavoriteFolder {
  NetworkFavoriteFolder(Map data)
    : id = data['id'] as String,
      name = data['name'] as String,
      count = data['count'] as int?,
      capabilities = Set<String>.from(data['capabilities'] as List? ?? []);
  final String id;
  final String name;
  final int? count;
  final Set<String> capabilities;
}

class NetworkFavoriteComic {
  NetworkFavoriteComic(String source, Map data)
    : summary = ComicSummary.fromJson(source, data),
      addedAt = data['addedAt'] == null
          ? null
          : DateTime.parse(data['addedAt'] as String);
  final ComicSummary summary;
  final DateTime? addedAt;
  FavoriteItem get item =>
      FavoriteItem(summary.identity, summary.title, summary: summary);
}

class NetworkFavoritePage {
  NetworkFavoritePage({
    required Iterable<NetworkFavoriteComic> items,
    this.totalPages,
    this.nextCursor,
    this.prevCursor,
    this.position,
    this.seek,
    this.pagination = 'page',
  }) : items = List.unmodifiable(items);
  final List<NetworkFavoriteComic> items;
  final int? totalPages;
  final String? nextCursor;
  final String? prevCursor;
  final String? position;
  final ComicSeekCapabilities? seek;
  final String pagination;

  ComicPage get comicPage => _FavoriteComicPage(this);
  static List<NetworkFavoriteComic> itemsFor(ComicPage? page) =>
      page is _FavoriteComicPage ? page.favorites.items : const [];
}

class _FavoriteComicPage extends ComicPage {
  _FavoriteComicPage(this.favorites)
    : super(
        items: favorites.items.map((item) => item.summary),
        totalPages: favorites.totalPages,
        pagination: favorites.pagination,
        nextCursor: favorites.nextCursor,
        prevCursor: favorites.prevCursor,
        position: favorites.position,
        seek: favorites.seek,
      );
  final NetworkFavoritePage favorites;
}

enum FavoriteWriteStatus { success, failed, unknown }

class FavoriteWriteResult {
  const FavoriteWriteResult(this.status, this.message);
  final FavoriteWriteStatus status;
  final String message;
}
