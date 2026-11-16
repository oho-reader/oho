import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/following.dart';

/// Read-modify-write operations are serialized by SQLite transactions.
class FollowingStore {
  FollowingStore(this._database);
  final AppDatabase _database;

  Stream<List<FollowingEntry>> watch() =>
      _database.select(_database.followingComics).watch().map((rows) {
        final entries = rows
            .map(
              (row) => FollowingEntry.fromJson(jsonDecode(row.metadata) as Map),
            )
            .toList();
        entries.sort((a, b) {
          final updates = (b.hasUpdates ? 1 : 0).compareTo(
            a.hasUpdates ? 1 : 0,
          );
          return updates != 0 ? updates : b.addedAt.compareTo(a.addedAt);
        });
        return entries;
      });

  Future<void> add(FollowingEntry entry) => _database
      .into(_database.followingComics)
      .insert(
        FollowingRecord(
          source: entry.comic.sourceId,
          comicId: entry.comic.id,
          metadata: jsonEncode(entry.toJson()),
        ),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> update(
    ComicIdentity comic,
    FollowingEntry Function(FollowingEntry) change,
  ) => _database.transaction(() async {
    final query = _database.select(
      _database.followingComics,
    )..where((t) => t.source.equals(comic.source) & t.comicId.equals(comic.id));
    final row = await query.getSingleOrNull();
    if (row == null) return;
    final next = change(
      FollowingEntry.fromJson(jsonDecode(row.metadata) as Map),
    );
    await (_database.update(_database.followingComics)..where(
          (t) => t.source.equals(comic.source) & t.comicId.equals(comic.id),
        ))
        .write(
          FollowingComicsCompanion(metadata: Value(jsonEncode(next.toJson()))),
        );
  });

  Future<void> delete(ComicIdentity comic) =>
      (_database.delete(_database.followingComics)..where(
            (t) => t.source.equals(comic.source) & t.comicId.equals(comic.id),
          ))
          .go();
}
