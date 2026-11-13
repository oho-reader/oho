import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_content.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/services/database/backup.dart';
import 'package:oho/data/services/database/comic_snapshots.dart';
import 'package:oho/data/services/database/database.dart';
import 'package:oho/data/services/database/favorites.dart';
import 'package:oho/data/services/database/sources.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_display.dart';

void main() {
  test('favorites backup retains shared content and inert plans without installing sources', () async {
    final original = AppDatabase.withExecutor(NativeDatabase.memory());
    final restored = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(original.close);
    addTearDown(restored.close);
    final content = ComicContentRepository(ComicSnapshotsStore(original));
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
      [(source: 'site', id: 'comic', title: 'Old title')],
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
    final row = (await FavoritesStore(restored).load()).comics.single;
    final summary = ComicSummary.fromJson(
      'site',
      jsonDecode(row.metadata!) as Map,
    );
    final registry = SourceRegistry(
      SourcesStore(restored),
      content: ComicContentRepository(ComicSnapshotsStore(restored)),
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
