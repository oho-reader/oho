import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/following.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/domain/favorites.dart' show FavoriteViewSettings;

/// Validated database-only snapshot. No source tables or local file catalogs.
class BackupRecords {
  BackupRecords({
    required this.lists,
    required this.comics,
    required this.memberships,
    required this.views,
    required this.settings,
    required this.history,
    required this.readLater,
    this.images = const [],
    this.following = const [],
    this.snapshots = const [],
    this.displays = const [],
  });
  final List<ImageFavorite> images;
  final List<FollowingEntry> following;
  final List<FavoriteList> lists;
  final List<FavoriteComic> comics;
  final List<FavoriteMembership> memberships;
  final List<FavoriteView> views;
  final List<FavoriteSetting> settings;
  final List<HistoryEntry> history;
  final List<ReadLaterEntry> readLater;
  final List<ComicSnapshotRecord> snapshots;
  final List<SourceDisplayRecord> displays;

  Map<String, Object?> toJson() => {
    'images': images.map((r) => r.toJson()).toList(),
    'following': following.map((r) => r.toJson()).toList(),
    'lists': lists.map((r) => r.toJson()).toList(),
    'comics': comics.map((r) => r.toJson()).toList(),
    'memberships': memberships.map((r) => r.toJson()).toList(),
    'views': views.map((r) => r.toJson()).toList(),
    'settings': settings.map((r) => r.toJson()).toList(),
    'history': history.map((r) => r.toJson()).toList(),
    'readLater': readLater.map((r) => r.toJson()).toList(),
    'snapshots': snapshots
        .map((r) => r.copyWith(sequencesJson: '{}').toJson())
        .toList(),
    'displays': displays.map((r) => r.toJson()).toList(),
  };

  factory BackupRecords.decode(Map data, {required bool favoritesOnly}) {
    List<T> rows<T>(String key, T Function(Map<String, dynamic>) decode) {
      final values = data[key];
      if (values is! List || values.length > 100000) {
        throw FormatException('无效的备份字段：$key');
      }
      return values
          .map((v) => decode(Map<String, dynamic>.from(v as Map)))
          .toList();
    }

    final result = BackupRecords(
      following: data.containsKey('following')
          ? rows('following', FollowingEntry.fromJson)
          : const [],
      images: data.containsKey('images')
          ? rows('images', ImageFavorite.fromJson)
          : const [],
      lists: rows('lists', FavoriteList.fromJson),
      comics: rows('comics', FavoriteComic.fromJson),
      memberships: rows('memberships', FavoriteMembership.fromJson),
      views: rows('views', FavoriteView.fromJson),
      settings: rows('settings', FavoriteSetting.fromJson),
      history: rows('history', HistoryEntry.fromJson),
      readLater: rows('readLater', ReadLaterEntry.fromJson),
      snapshots: rows('snapshots', ComicSnapshotRecord.fromJson),
      displays: rows('displays', SourceDisplayRecord.fromJson),
    );
    void unique(Iterable<Object> values) {
      final list = values.toList();
      if (list.toSet().length != list.length) {
        throw const FormatException('备份包含重复记录');
      }
    }

    unique(result.following.map((r) => r.comic.identity.key));
    unique(result.images.map((r) => r.key));
    unique(result.snapshots.map((r) => ComicIdentity(r.source, r.comicId).key));
    unique(result.displays.map((r) => r.source));
    for (final row in result.displays) {
      if (row.source.isEmpty || row.source.length > 1024) {
        throw const FormatException('无效的展示声明身份');
      }
      SourceDisplay.fromJson(jsonDecode(row.declarationJson) as Map);
    }
    for (final row in result.snapshots) {
      final value = ComicSummary.fromJson(
        row.source,
        jsonDecode(row.contentJson) as Map,
      );
      if (value.id != row.comicId ||
          value.id.isEmpty ||
          value.title.isEmpty ||
          row.source.isEmpty ||
          row.source.length > 1024 ||
          row.comicId.length > 4096 ||
          row.sequencesJson != '{}') {
        throw const FormatException('无效的共享漫画快照');
      }
      // A retained plan can have changed since a field was observed. Intrinsic
      // states/items are validated above; projection hides incompatible values
      // until a new request supplies them under the current declaration.
    }
    unique(result.lists.map((r) => r.id));
    unique(result.lists.map((r) => r.name));
    final lists = result.lists.map((r) => r.id).toSet();
    String key(String source, String id) {
      if (source.isEmpty ||
          id.isEmpty ||
          source.length > 1024 ||
          id.length > 4096) {
        throw const FormatException('无效的漫画身份');
      }
      return ComicIdentity(source, id).key;
    }

    void summary(String source, String id, String? raw) {
      if (raw == null) return;
      final value = ComicSummary.fromJson(source, jsonDecode(raw) as Map);
      if (value.id != id) throw const FormatException('漫画摘要身份不匹配');
    }

    final comics = result.comics.map((r) => key(r.source, r.comicId)).toSet();
    unique(result.comics.map((r) => key(r.source, r.comicId)));
    unique(
      result.memberships.map((r) => '${r.listId}:${key(r.source, r.comicId)}'),
    );
    unique(result.history.map((r) => key(r.source, r.comicId)));
    unique(result.readLater.map((r) => key(r.source, r.comicId)));
    unique(result.views.map((r) => r.key));
    for (final row in result.lists) {
      if (row.id <= 0 ||
          row.name.trim().isEmpty ||
          row.name.length > 1024 ||
          row.sortOrder < 0) {
        throw const FormatException('无效的收藏分组');
      }
    }
    for (final row in result.comics) {
      if (row.title.isEmpty || row.addedAt < 0) {
        throw const FormatException('无效的收藏记录');
      }
      summary(row.source, row.comicId, row.metadata);
    }
    for (final row in result.memberships) {
      if (!lists.contains(row.listId) ||
          !comics.contains(key(row.source, row.comicId)) ||
          row.sortOrder < 0 ||
          row.addedAt < 0) {
        throw const FormatException('收藏分组关联无效');
      }
    }
    for (final row in result.views) {
      if (favoritesOnly && !row.key.startsWith('local/')) {
        throw const FormatException('本地收藏文件包含其他展示设置');
      }
      if (row.key.startsWith('local/') &&
          row.key != 'local/all' &&
          !lists.contains(int.tryParse(row.key.substring(6)))) {
        throw const FormatException('收藏展示设置引用无效分组');
      }
      FavoriteViewSettings.decode(row.data);
    }
    if (result.settings.length > 1 ||
        result.settings.any(
          (r) =>
              r.id != 0 ||
              (r.lastVisitedListId != null &&
                  !lists.contains(r.lastVisitedListId)),
        )) {
      throw const FormatException('无效的收藏设置');
    }
    for (final row in result.history) {
      if (row.chapterId.isEmpty ||
          row.pageCount <= 0 ||
          row.pageIndex < 0 ||
          row.pageIndex >= row.pageCount ||
          !row.pageOffset.isFinite ||
          row.pageOffset < 0 ||
          row.pageOffset > 1 ||
          row.chapterNumber <= 0 ||
          (!row.hasMultipleChapters && row.chapterNumber != 1) ||
          row.lastReadAtMicros < 0 ||
          row.lastReadAtMicros > 8640000000000000000) {
        throw const FormatException('无效的阅读进度');
      }
      summary(row.source, row.comicId, row.summaryJson);
    }
    for (final row in result.readLater) {
      if (row.title.isEmpty || row.addedAtMicros < 0) {
        throw const FormatException('无效的稍后再看记录');
      }
      summary(row.source, row.comicId, row.summaryJson);
    }
    if (favoritesOnly &&
        (result.history.isNotEmpty ||
            result.readLater.isNotEmpty ||
            result.following.isNotEmpty)) {
      throw const FormatException('收藏文件不能包含历史或稍后再看');
    }
    return result;
  }
}

/// Aggregates complete operations across tables in a single transaction.
class BackupStore {
  BackupStore(this._database);
  final AppDatabase _database;

  Future<BackupRecords> snapshot({
    required bool favoritesOnly,
    Set<String>? comicKeys,
    Set<int>? listIds,
  }) => _database.transaction(() async {
    final allLists = await (_database.select(
      _database.favoriteLists,
    )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get();
    final allComics = await _database.select(_database.favoriteComics).get();
    final allMembers = await _database
        .select(_database.favoriteMemberships)
        .get();
    final selectedKeys =
        comicKeys ??
        (listIds == null
            ? null
            : {
                for (final m in allMembers)
                  if (listIds.contains(m.listId))
                    ComicIdentity(m.source, m.comicId).key,
              });
    final comics = allComics
        .where(
          (c) =>
              selectedKeys == null ||
              selectedKeys.contains(ComicIdentity(c.source, c.comicId).key),
        )
        .toList();
    final keys = comics
        .map((c) => ComicIdentity(c.source, c.comicId).key)
        .toSet();
    final members = allMembers
        .where(
          (m) =>
              keys.contains(ComicIdentity(m.source, m.comicId).key) &&
              (listIds == null || listIds.contains(m.listId)),
        )
        .toList();
    final usedLists = members.map((m) => m.listId).toSet();
    final lists = allLists
        .where(
          (l) =>
              (listIds == null || listIds.contains(l.id)) &&
              (selectedKeys == null ||
                  usedLists.contains(l.id) ||
                  listIds?.contains(l.id) == true),
        )
        .toList();
    final selected = lists.map((l) => l.id).toSet();
    final settings = await _database.select(_database.favoriteSettings).get();
    final history = favoritesOnly
        ? <HistoryEntry>[]
        : await _database.select(_database.readingHistory).get();
    final readLater = favoritesOnly
        ? <ReadLaterEntry>[]
        : await _database.select(_database.readLaterComics).get();
    final following = favoritesOnly
        ? <FollowingEntry>[]
        : (await _database.select(_database.followingComics).get())
              .map(
                (row) =>
                    FollowingEntry.fromJson(jsonDecode(row.metadata) as Map),
              )
              .toList();
    final retained = {
      for (final entry in following) entry.comic.identity.key,
      ...keys,
      for (final row in history) ComicIdentity(row.source, row.comicId).key,
      for (final row in readLater) ComicIdentity(row.source, row.comicId).key,
    };
    final snapshots = (await _database.select(_database.comicSnapshots).get())
        .where(
          (row) =>
              retained.contains(ComicIdentity(row.source, row.comicId).key),
        )
        .toList();
    final sources = snapshots.map((row) => row.source).toSet();
    final images = (await _database.select(_database.imageFavorites).get())
        .map((row) => ImageFavorite.fromJson(jsonDecode(row.metadata) as Map))
        .where(
          (value) =>
              selectedKeys == null ||
              selectedKeys.contains(value.comic.identity.key),
        )
        .toList();
    return BackupRecords(
      images: images,
      following: following,
      lists: lists,
      comics: [
        for (final row in comics) row.copyWith(metadata: const Value(null)),
      ],
      memberships: members,
      views: (await _database.select(_database.favoriteViews).get())
          .where(
            (v) =>
                (!favoritesOnly && !v.key.startsWith('local/')) ||
                v.key == 'local/all' ||
                (v.key.startsWith('local/') &&
                    selected.contains(int.tryParse(v.key.substring(6)))),
          )
          .toList(),
      settings: settings
          .map(
            (s) => FavoriteSetting(
              id: s.id,
              lastVisitedListId: selected.contains(s.lastVisitedListId)
                  ? s.lastVisitedListId
                  : null,
            ),
          )
          .toList(),
      history: [
        for (final row in history)
          row.copyWith(
            summaryJson: const Value(null),
            comicTitle: const Value(null),
            coverUrl: const Value(null),
          ),
      ],
      readLater: [
        for (final row in readLater)
          row.copyWith(
            summaryJson: const Value(null),
            coverUrl: const Value(null),
          ),
      ],
      snapshots: snapshots,
      displays: (await _database.select(_database.sourceDisplays).get())
          .where((row) => sources.contains(row.source))
          .toList(),
    );
  });

  Future<void> restore(
    BackupRecords data, {
    required bool favoritesOnly,
    required bool replace,
  }) => _database.transaction(() async {
    if (replace) {
      await _database.delete(_database.imageFavorites).go();
      await _database.delete(_database.favoriteMemberships).go();
      await _database.delete(_database.favoriteComics).go();
      await _database.delete(_database.favoriteLists).go();
      await _database.delete(_database.favoriteSettings).go();
      final views = _database.delete(_database.favoriteViews);
      if (favoritesOnly) views.where((t) => t.key.like('local/%'));
      await views.go();
      if (!favoritesOnly) {
        await _database.delete(_database.readingHistory).go();
        await _database.delete(_database.readLaterComics).go();
        await _database.delete(_database.followingComics).go();
      }
    }
    for (final image in data.images) {
      await _database
          .into(_database.imageFavorites)
          .insert(
            ImageFavoriteRecord(
              key: image.key,
              metadata: jsonEncode(image.toJson()),
              addedAt: image.addedAt.microsecondsSinceEpoch,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    // Existing newer content wins during merges. Replacement may replace only
    // included identities. Source installation is coordinated separately.
    for (final row in data.snapshots) {
      final snapshot = row.copyWith(sequencesJson: '{}');
      if (replace) {
        await _database
            .into(_database.comicSnapshots)
            .insertOnConflictUpdate(snapshot);
      } else {
        await _database
            .into(_database.comicSnapshots)
            .insert(snapshot, mode: InsertMode.insertOrIgnore);
      }
    }
    for (final row in data.displays) {
      await _database
          .into(_database.sourceDisplays)
          .insert(row, mode: InsertMode.insertOrIgnore);
    }
    final existingLists = await _database.select(_database.favoriteLists).get();
    final mapping = <int, int>{};
    var order =
        existingLists.fold(
          -1,
          (int n, l) => l.sortOrder > n ? l.sortOrder : n,
        ) +
        1;
    for (final list in data.lists) {
      final current = existingLists
          .where((l) => l.name == list.name)
          .firstOrNull;
      mapping[list.id] =
          current?.id ??
          await _database
              .into(_database.favoriteLists)
              .insert(
                FavoriteListsCompanion.insert(
                  name: list.name,
                  sortOrder: Value(order++),
                ),
              );
    }
    for (final row in data.comics) {
      await _database
          .into(_database.favoriteComics)
          .insert(row, mode: InsertMode.insertOrIgnore);
    }
    final oldMembers = await _database
        .select(_database.favoriteMemberships)
        .get();
    final nextOrder = <int, int>{};
    for (final m in oldMembers) {
      if ((nextOrder[m.listId] ?? 0) <= m.sortOrder) {
        nextOrder[m.listId] = m.sortOrder + 1;
      }
    }
    final members = data.memberships.toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final row in members) {
      final listId = mapping[row.listId]!;
      final order = nextOrder[listId] ?? 0;
      await _database
          .into(_database.favoriteMemberships)
          .insert(
            FavoriteMembership(
              listId: listId,
              source: row.source,
              comicId: row.comicId,
              addedAt: row.addedAt,
              sortOrder: order,
            ),
            mode: InsertMode.insertOrIgnore,
          );
      nextOrder[listId] = order + 1;
    }
    for (final row in data.views) {
      var key = row.key;
      if (key.startsWith('local/') && key != 'local/all') {
        final mapped = mapping[int.tryParse(key.substring(6))];
        if (mapped == null) continue;
        key = 'local/$mapped';
      }
      await _database
          .into(_database.favoriteViews)
          .insert(
            FavoriteView(key: key, data: row.data),
            mode: InsertMode.insertOrIgnore,
          );
    }
    for (final row in data.settings) {
      await _database
          .into(_database.favoriteSettings)
          .insert(
            FavoriteSetting(
              id: row.id,
              lastVisitedListId: mapping[row.lastVisitedListId],
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    if (!favoritesOnly) {
      for (final entry in data.following) {
        await _database
            .into(_database.followingComics)
            .insert(
              FollowingRecord(
                source: entry.comic.sourceId,
                comicId: entry.comic.id,
                metadata: jsonEncode(entry.toJson()),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      final history = {
        for (final row
            in await _database.select(_database.readingHistory).get())
          ComicIdentity(row.source, row.comicId).key: row,
      };
      for (final row in data.history) {
        final current = history[ComicIdentity(row.source, row.comicId).key];
        if (current == null ||
            row.lastReadAtMicros > current.lastReadAtMicros) {
          await _database
              .into(_database.readingHistory)
              .insertOnConflictUpdate(row);
        }
      }
      for (final row in data.readLater) {
        await _database
            .into(_database.readLaterComics)
            .insert(row, mode: InsertMode.insertOrIgnore);
      }
    }
  });
}
