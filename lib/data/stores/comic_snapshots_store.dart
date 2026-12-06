import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/comic.dart';

/// Shared content storage and snapshot-aware watches.
/// Relationship stores only seed missing identities.
class ComicSnapshotsStore {
  ComicSnapshotsStore(this.database);
  final AppDatabase database;

  Stream<T> watch<T>(
    Set<TableInfo<Table, Object?>> tables,
    Future<T> Function() load,
  ) {
    final readsFrom = {...tables, database.comicSnapshots};
    final key =
        (readsFrom.map((table) => table.actualTableName).toList()..sort()).join(
          ',',
        );
    return database
        .customSelect(
          // Drift caches watches by SQL and variables, not by readsFrom.
          'SELECT ? AS snapshot_watch',
          variables: [Variable.withString(key)],
          readsFrom: readsFrom,
        )
        .watch()
        .asyncMap((_) => database.transaction(load));
  }

  Future<ComicSummary?> load(ComicIdentity identity) async {
    final row =
        await (database.select(database.comicSnapshots)..where(
              (t) =>
                  t.source.equals(identity.source) &
                  t.comicId.equals(identity.id),
            ))
            .getSingleOrNull();
    return row == null
        ? null
        : ComicSummary.fromJson(row.source, jsonDecode(row.contentJson) as Map);
  }

  Future<Map<String, ComicSummary>> loadMany(
    Iterable<ComicIdentity> identities,
  ) async {
    final unique = {for (final identity in identities) identity.key: identity};
    final values = unique.values.toList();
    final result = <String, ComicSummary>{};
    // Stay below SQLite's conservative parameter and expression limits.
    for (var start = 0; start < values.length; start += 400) {
      final batch = values.skip(start).take(400).toList();
      final rows =
          await (database.select(database.comicSnapshots)..where(
                (t) => batch
                    .map(
                      (identity) =>
                          t.source.equals(identity.source) &
                          t.comicId.equals(identity.id),
                    )
                    .reduce((a, b) => a | b),
              ))
              .get();
      for (final row in rows) {
        result[ComicIdentity(
          row.source,
          row.comicId,
        ).key] = ComicSummary.fromJson(
          row.source,
          jsonDecode(row.contentJson) as Map,
        );
      }
    }
    return result;
  }

  Future<int> latestSequence() async {
    var latest = 0;
    for (final row in await database.select(database.comicSnapshots).get()) {
      for (final value in (jsonDecode(row.sequencesJson) as Map).values) {
        if (value is int && value > latest) latest = value;
      }
    }
    return latest;
  }

  Future<void> seed(ComicSummary summary) => database.transaction(() async {
    final row =
        await (database.select(database.comicSnapshots)..where(
              (t) =>
                  t.source.equals(summary.sourceId) &
                  t.comicId.equals(summary.id),
            ))
            .getSingleOrNull();
    if (row == null) {
      await database
          .into(database.comicSnapshots)
          .insert(
            ComicSnapshotsCompanion.insert(
              source: summary.sourceId,
              comicId: summary.id,
              contentJson: jsonEncode(summary.toJson()),
              sequencesJson: '{}',
            ),
            mode: InsertMode.insertOrIgnore,
          );
      return;
    }
    final content = Map<String, Object?>.from(
      jsonDecode(row.contentJson) as Map,
    );
    var changed = false;
    final currentCover = content['coverUrl'] as String?;
    if ((currentCover == null || currentCover.isEmpty) &&
        summary.coverUrl?.isNotEmpty == true) {
      content['coverUrl'] = summary.coverUrl;
      changed = true;
    }
    if (content['title'] == summary.id &&
        summary.title.isNotEmpty &&
        summary.title != summary.id) {
      content['title'] = summary.title;
      changed = true;
    }
    if (!changed) return;
    await database
        .into(database.comicSnapshots)
        .insertOnConflictUpdate(
          ComicSnapshotRecord(
            source: summary.sourceId,
            comicId: summary.id,
            contentJson: jsonEncode(content),
            sequencesJson: row.sequencesJson,
          ),
        );
  });

  Future<void> observe(
    String source,
    Map<String, Object?> comic,
    int sequence,
  ) => observeMany(source, [comic], sequence);

  Future<void> observeMany(
    String source,
    List<Map<String, Object?>> comics,
    int sequence,
  ) async {
    if (comics.isEmpty) return;
    await database.transaction(() async {
      final ids = <String>[];
      final seen = <String>{};
      for (final comic in comics) {
        final id = comic['id'] as String?;
        if (id != null && seen.add(id)) ids.add(id);
      }
      if (ids.isEmpty) return;

      final existing = <String, ComicSnapshotRecord>{};
      for (var start = 0; start < ids.length; start += 400) {
        final chunk = ids.skip(start).take(400).toList();
        final rows = await (database.select(
          database.comicSnapshots,
        )..where((t) => t.source.equals(source) & t.comicId.isIn(chunk))).get();
        for (final row in rows) {
          existing[row.comicId] = row;
        }
      }

      final contents = <String, Map<String, Object?>>{};
      final sequenceMaps = <String, Map<String, dynamic>>{};
      final dirty = <String>{};

      for (final comic in comics) {
        final id = comic['id'] as String?;
        if (id == null) continue;
        final row = existing[id];
        final content = contents.putIfAbsent(
          id,
          () => row == null
              ? <String, Object?>{'id': id}
              : Map<String, Object?>.from(jsonDecode(row.contentJson) as Map),
        );
        final sequences = sequenceMaps.putIfAbsent(
          id,
          () => row == null
              ? <String, dynamic>{}
              : Map<String, dynamic>.from(jsonDecode(row.sequencesJson) as Map),
        );
        final fields = Map<String, Object?>.from(
          content['fields'] as Map? ?? {},
        );
        var comicChanged = row == null;

        void accept(
          String key,
          Object? current,
          Object? next,
          void Function() apply,
        ) {
          if (sequence < (sequences[key] as int? ?? -1)) return;
          if (_jsonEqual(current, next) && sequences.containsKey(key)) return;
          sequences[key] = sequence;
          apply();
          comicChanged = true;
        }

        for (final entry in comic.entries) {
          if (entry.key == 'fields' ||
              entry.key == 'observed' ||
              entry.key == 'chapters') {
            continue;
          }
          accept(
            'base:${entry.key}',
            content[entry.key],
            entry.value,
            () => content[entry.key] = entry.value,
          );
        }
        for (final entry in (comic['fields'] as Map? ?? {}).entries) {
          final value = entry.value as Map;
          if (value['state'] == 'unavailable') continue;
          final fieldKey = entry.key as String;
          accept(
            'field:$fieldKey',
            fields[fieldKey],
            value,
            () => fields[fieldKey] = value,
          );
        }
        if (comicChanged) {
          content['fields'] = fields;
          dirty.add(id);
        }
      }

      if (dirty.isEmpty) return;
      final records = [
        for (final id in dirty)
          ComicSnapshotRecord(
            source: source,
            comicId: id,
            contentJson: jsonEncode(contents[id]),
            sequencesJson: jsonEncode(sequenceMaps[id]),
          ),
      ];
      await database.batch((batch) {
        batch.insertAllOnConflictUpdate(database.comicSnapshots, records);
      });
    });
  }

  static bool _jsonEqual(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final entry in a.entries) {
        if (!b.containsKey(entry.key) ||
            !_jsonEqual(entry.value, b[entry.key])) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_jsonEqual(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  Future<void> saveDisplay(String source, Map<String, Object?> display) =>
      database
          .into(database.sourceDisplays)
          .insertOnConflictUpdate(
            SourceDisplayRecord(
              source: source,
              declarationJson: jsonEncode(display),
            ),
          );

  Future<Map<String, Map<String, Object?>>> displays() async => {
    for (final row in await database.select(database.sourceDisplays).get())
      row.source: Map<String, Object?>.from(
        jsonDecode(row.declarationJson) as Map,
      ),
  };
}
