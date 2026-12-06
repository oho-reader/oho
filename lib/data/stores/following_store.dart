import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/following.dart';

/// Read-modify-write operations are serialized by SQLite transactions.
class FollowingStore {
  FollowingStore(this._database, [ComicSnapshotsStore? snapshots])
    : _snapshots = snapshots ?? ComicSnapshotsStore(_database);

  final AppDatabase _database;
  final ComicSnapshotsStore _snapshots;

  Stream<List<FollowingEntry>> watch() =>
      _snapshots.watch({_database.followingComics}, _load);

  Stream<Set<String>> watchKeys() => _database
      .customSelect(
        'SELECT source, comic_id FROM following_comics',
        readsFrom: {_database.followingComics},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            ComicIdentity(
              row.read<String>('source'),
              row.read<String>('comic_id'),
            ).key,
        },
      );

  Future<List<FollowingEntry>> _load() async {
    final rows = await _database.select(_database.followingComics).get();
    final summaries = await _snapshots.loadMany(
      rows.map((row) => ComicIdentity(row.source, row.comicId)),
    );
    final entries = [
      for (final row in rows)
        _hydrate(
          FollowingEntry.fromJson(jsonDecode(row.metadata) as Map),
          summaries[ComicIdentity(row.source, row.comicId).key],
        ),
    ];
    entries.sort((a, b) {
      final updates = (b.hasUpdates ? 1 : 0).compareTo(a.hasUpdates ? 1 : 0);
      return updates != 0 ? updates : b.addedAt.compareTo(a.addedAt);
    });
    return entries;
  }

  static FollowingEntry _hydrate(FollowingEntry entry, ComicSummary? summary) =>
      summary == null ? entry : entry.withComic(summary);

  Future<void> add(FollowingEntry entry) => _database.transaction(() async {
    await _snapshots.seed(entry.comic);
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
  });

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
    await _snapshots.seed(next.comic);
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
