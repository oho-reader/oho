import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';

void main() {
  test('ComicSnapshotsStore.seed backfills empty coverUrl without clobbering sequences or populated covers', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final store = ComicSnapshotsStore(database);

    // Simulate an initial observation with sequence tracking but missing coverUrl.
    await store.observe('site', {
      'id': 'book',
      'title': 'book',
      'fields': <String, Object?>{},
    }, 42);

    await store.seed(
      const ComicSummary(
        sourceId: 'site',
        id: 'book',
        title: 'Real Title',
        coverUrl: 'https://example.invalid/cover.jpg',
      ),
    );

    final loaded = await store.load(const ComicIdentity('site', 'book'));
    expect(loaded?.title, 'Real Title');
    expect(loaded?.coverUrl, 'https://example.invalid/cover.jpg');

    final record = await database.select(database.comicSnapshots).getSingle();
    expect(jsonDecode(record.sequencesJson), {'base:id': 42, 'base:title': 42});

    // Subsequent seed with a different coverUrl does not overwrite non-empty coverUrl.
    await store.seed(
      const ComicSummary(
        sourceId: 'site',
        id: 'book',
        title: 'Other Title',
        coverUrl: 'https://example.invalid/other.jpg',
      ),
    );
    final afterSecondSeed = await store.load(
      const ComicIdentity('site', 'book'),
    );
    expect(afterSecondSeed?.title, 'Real Title');
    expect(afterSecondSeed?.coverUrl, 'https://example.invalid/cover.jpg');
  });
}
