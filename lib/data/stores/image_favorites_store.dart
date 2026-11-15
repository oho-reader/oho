import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/image_favorite.dart';

class ImageFavoritesStore {
  ImageFavoritesStore(this._database);
  final AppDatabase _database;

  Stream<List<ImageFavorite>> watch() =>
      (_database.select(_database.imageFavorites)..orderBy([
            (t) => OrderingTerm.desc(t.addedAt),
            (t) => OrderingTerm.asc(t.key),
          ]))
          .watch()
          .map(
            (rows) => rows
                .map(
                  (row) =>
                      ImageFavorite.fromJson(jsonDecode(row.metadata) as Map),
                )
                .toList(),
          );

  Future<bool> contains(String key) async =>
      await (_database.select(
        _database.imageFavorites,
      )..where((t) => t.key.equals(key))).getSingleOrNull() !=
      null;

  Future<void> add(ImageFavorite value) async {
    await _database
        .into(_database.imageFavorites)
        .insert(
          ImageFavoriteRecord(
            key: value.key,
            metadata: jsonEncode(value.toJson()),
            addedAt: value.addedAt.microsecondsSinceEpoch,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> remove(String key) async {
    await (_database.delete(
      _database.imageFavorites,
    )..where((t) => t.key.equals(key))).go();
  }
}
