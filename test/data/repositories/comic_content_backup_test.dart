import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/services/database/app_database.dart' show AppDatabase;
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/source_display.dart';

void main() {
  test('favorites backup retains shared content and inert plans without installing sources', () async {
    final original = AppDatabase.withExecutor(NativeDatabase.memory());
    final restored = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(original.close);
    addTearDown(restored.close);
    final content = ComicSnapshotRepository(ComicSnapshotsStore(original));
    await content.saveDisplay('site', {
      'fields': {
        'pages': {'label': 'Pages', 'type': 'text', 'action': 'none'},
      },
      'list': {
        'stats': ['pages'],
      },
      'detail': ['pages'],
      'capabilities': {
        'getComic': ['pages'],
      },
    });
    await content.observe('site', {
      'id': 'comic',
      'title': 'Observed title',
      'fields': {
        'pages': {
          'state': 'value',
          'items': [
            {'text': '42 P'},
          ],
        },
      },
    }, 900);
    final favorites = FavoritesStore(original);
    final folder = await favorites.createList('Saved');
    await favorites.add(
      const [FavoriteItem(ComicIdentity('site', 'comic'), 'Old title')],
      {folder},
    );
    // Unrelated online observations are not portable library records.
    await content.observe('site', {
      'id': 'other',
      'title': 'Not saved',
      'fields': {},
    }, 901);
    final raw = (await BackupStore(original).snapshot(favoritesOnly: true))
        .toJson();
    final decoded = BackupRecords.decode(
      jsonDecode(jsonEncode(raw)) as Map,
      favoritesOnly: true,
    );
    expect(decoded.snapshots.length, 1);
    expect(decoded.snapshots.single.sequencesJson, '{}');
    expect(decoded.displays.single.source, 'site');
    await BackupStore(restored)
        .restore(decoded, favoritesOnly: true, replace: true);
    final restoredFavorites = await FavoritesStore(restored).load();
    final row = restoredFavorites.comics.single;
    final summary = restoredFavorites.summary(row);
    final registry = SourceRegistry(
      SourcesStore(restored),
      snapshots: ComicSnapshotRepository(ComicSnapshotsStore(restored)),
    );
    addTearDown(registry.dispose);
    await registry.restoreDisplays();
    expect(registry.records, isEmpty);
    expect(row.title, 'Observed title');
    expect(
      ComicProjection.from(summary, registry.display('site')!).stats,
      '42 P',
    );
    expect(
      (await FavoritesStore(restored).load()).memberships.single.listId,
      isPositive,
    );
  });
}
