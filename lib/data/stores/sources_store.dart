import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/models/source.dart';
import 'package:oho/data/services/database/app_database.dart';

class SourcesStore {
  SourcesStore(this._database);
  final AppDatabase _database;

  Future<List<SourceData>> list() async => [
    for (final row in await (_database.select(
      _database.sources,
    )..orderBy([(row) => OrderingTerm.asc(row.id)])).get())
      SourceData(
        id: row.id,
        manifestJson: row.manifestJson,
        scriptName: row.scriptName,
        enabled: row.enabled,
        sortOrder: row.sortOrder,
        repositoryUrl: row.repositoryUrl,
      ),
  ];

  Future<void> reorder(List<String> ids) => _database.transaction(() async {
    for (var i = 0; i < ids.length; i++) {
      await (_database.update(_database.sources)
            ..where((row) => row.id.equals(ids[i])))
          .write(SourcesCompanion(sortOrder: Value(i)));
    }
  });

  Future<void> save(SourceData record) => _database
      .into(_database.sources)
      .insertOnConflictUpdate(
        SourceRecord(
          id: record.id,
          manifestJson: record.manifestJson,
          scriptName: record.scriptName,
          enabled: record.enabled,
          sortOrder: record.sortOrder,
          repositoryUrl: record.repositoryUrl,
        ),
      );

  Future<void> setEnabled(String id, bool enabled) async {
    await (_database.update(_database.sources)
          ..where((row) => row.id.equals(id)))
        .write(SourcesCompanion(enabled: Value(enabled)));
  }

  Future<void> remove(String id) => _database.transaction(() async {
    await (_database.delete(
      _database.sourceSettings,
    )..where((row) => row.sourceId.equals(id))).go();
    await (_database.delete(
      _database.sourceState,
    )..where((row) => row.sourceId.equals(id))).go();
    await (_database.delete(
      _database.sources,
    )..where((row) => row.id.equals(id))).go();
  });

  Future<Map<String, Object?>> backupState(String id) async => {
    'settings': [
      for (final row in await (_database.select(
        _database.sourceSettings,
      )..where((t) => t.sourceId.equals(id))).get())
        {
          'key': row.key,
          'secret': row.secret,
          'value': row.valueJson == null ? null : jsonDecode(row.valueJson!),
        },
    ],
    'state': {
      for (final row in await (_database.select(
        _database.sourceState,
      )..where((t) => t.sourceId.equals(id))).get())
        row.key: jsonDecode(row.valueJson),
    },
  };

  Future<void> restoreState(String id, Map<String, Object?> data) =>
      _database.transaction(() async {
        await (_database.delete(
          _database.sourceSettings,
        )..where((t) => t.sourceId.equals(id))).go();
        await (_database.delete(
          _database.sourceState,
        )..where((t) => t.sourceId.equals(id))).go();
        for (final item in data['settings'] as List) {
          final row = item as Map;
          await _database
              .into(_database.sourceSettings)
              .insert(
                SourceSettingRecord(
                  sourceId: id,
                  key: row['key'] as String,
                  secret: row['secret'] as bool,
                  valueJson: row['secret'] == true
                      ? null
                      : jsonEncode(row['value']),
                ),
              );
        }
        for (final entry in (data['state'] as Map).entries) {
          await saveState(id, entry.key as String, entry.value);
        }
      });

  Future<({bool secret, String? valueJson})?> setting(
    String sourceId,
    String key,
  ) async {
    final row =
        await (_database.select(_database.sourceSettings)..where(
              (row) => row.sourceId.equals(sourceId) & row.key.equals(key),
            ))
            .getSingleOrNull();
    return row == null ? null : (secret: row.secret, valueJson: row.valueJson);
  }

  Future<void> saveSetting(
    String sourceId,
    String key,
    Object? value, {
    required bool secret,
  }) async {
    if (value == null) {
      await (_database.delete(_database.sourceSettings)..where(
            (row) => row.sourceId.equals(sourceId) & row.key.equals(key),
          ))
          .go();
      return;
    }
    await _database
        .into(_database.sourceSettings)
        .insertOnConflictUpdate(
          SourceSettingRecord(
            sourceId: sourceId,
            key: key,
            secret: secret,
            valueJson: secret ? null : jsonEncode(value),
          ),
        );
  }

  Future<void> saveSettings(
    String sourceId,
    Map<String, ({Object? value, bool secret})> values,
  ) => _database.transaction(() async {
    for (final entry in values.entries) {
      await saveSetting(
        sourceId,
        entry.key,
        entry.value.value,
        secret: entry.value.secret,
      );
    }
  });

  Future<Object?> state(String sourceId, String key) async {
    final row =
        await (_database.select(_database.sourceState)..where(
              (row) => row.sourceId.equals(sourceId) & row.key.equals(key),
            ))
            .getSingleOrNull();
    return row == null ? null : jsonDecode(row.valueJson);
  }

  Future<void> saveState(String sourceId, String key, Object? value) async {
    if (value == null) {
      await (_database.delete(_database.sourceState)..where(
            (row) => row.sourceId.equals(sourceId) & row.key.equals(key),
          ))
          .go();
    } else {
      await _database
          .into(_database.sourceState)
          .insertOnConflictUpdate(
            SourceStateRecord(
              sourceId: sourceId,
              key: key,
              valueJson: jsonEncode(value),
            ),
          );
    }
  }
}
