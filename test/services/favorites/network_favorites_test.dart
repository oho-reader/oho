import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/services/favorites/network_favorites.dart';
import 'package:oho/services/source/catalog.dart';

import '../../support/network_favorites_fixture.dart';
import '../../support/source_secrets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late SourceService sources;
  late NetworkFavoritesFixture fixture;
  late NetworkFavorites network;
  late Favorites local;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_network_favorites');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    fixture = NetworkFavoritesFixture();
    sources = SourceService(
      SourcesModel(SourcesRepository(database), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: fixture.start,
    );
    await sources.initialize();
    await sources.install(
      await SourceImport.read(
        'fake.js',
        Stream.value(utf8.encode(networkFavoriteScript)),
      ),
    );
    network = NetworkFavorites(await sources.load('network.fake'));
    local = Favorites(FavoritesRepository(database));
  });
  tearDown(() async {
    await sources.close();
    await database.close();
    await directory.delete(recursive: true);
  });

  test(
    'Browsing reads only the requested website page in server order',
    () async {
      expect(sources.model.favoriteSources.single.id, 'network.fake');
      final folders = await network.folders();
      expect(folders.first.count, 3);
      expect(folders.last.capabilities, isEmpty);
      fixture.failSecondPage = true;
      final first = await network.page('remote', 1);
      expect(first.totalPages, 2);
      expect(first.items.map((c) => c.summary.title), ['Remote 1', 'Remote 2']);
      expect(first.items.first.summary.tags.single.name, 'Tag 1');
      expect(first.items.first.addedAt, DateTime.utc(2026, 10, 30));
      expect(
        fixture.calls
            .where((c) => c.method == 'getFavoriteComics')
            .map((c) => c.args),
        [
          {'folderId': 'remote', 'page': 1},
        ],
      );
      fixture.failSecondPage = false;
      fixture.calls.clear();
      expect((await network.page('remote', 2)).items.single.summary.id, '3');
      expect(fixture.calls.single.args, {'folderId': 'remote', 'page': 2});
    },
  );

  test('Invalid page numbers never reach the source', () async {
    await expectLater(
      network.page('remote', 0),
      throwsA(isA<SourceException>()),
    );
    expect(fixture.calls, isEmpty);
  });

  test('Folderless favorites require one stable container without folder mutations', () async {
    fixture.hasFolders = false;
    fixture.canCreate = false;
    expect(network.hasFolders, isFalse);
    await expectLater(network.folders(), throwsA(isA<SourceException>()));
    fixture.folders.removeLast();
    await expectLater(network.folders(), throwsA(isA<SourceException>()));
    fixture.folders.single['capabilities'] = ['add', 'remove'];
    final folder = (await network.folders()).single;
    expect((await network.page(folder.id, 1)).items, hasLength(2));
    fixture.comics[folder.id]!.clear();
    expect((await network.folders()).single.id, folder.id);
    final empty = await network.page(folder.id, 1);
    expect(empty.items, isEmpty);
    expect(empty.totalPages, 1);
    fixture.folders.clear();
    await expectLater(network.folders(), throwsA(isA<SourceException>()));
  });

  test('Readonly writes never reach the website', () async {
    final folders = await network.folders();
    await expectLater(
      network.add(folders.last, ['1']),
      throwsA(isA<SourceException>()),
    );
    expect(fixture.calls.where((c) => c.method == 'addFavorite'), isEmpty);
  });

  test(
    'Writes mutate the website and refreshed pages reflect acknowledged state',
    () async {
      final folder = (await network.folders()).first;
      await network.rename(folder, 'New name');
      expect((await network.folders()).first.name, 'New name');
      await network.remove(folder, ['1']);
      expect(
        (await network.page(folder.id, 1)).items.map((c) => c.summary.id),
        ['2', '3'],
      );
      await network.create('New folder');
      expect((await network.folders()).last.name, 'New folder');
      await network.delete(folder);
      expect(
        (await network.folders()).map((f) => f.id),
        isNot(contains('remote')),
      );
    },
  );

  test(
    'Explicit conversion alone traverses all pages and copies atomically',
    () async {
      final comics = await network.allComics('remote');
      final id = await local.copyToLocal(
        comics.map((c) => c.item).toList(),
        name: 'Copied',
      );
      final snapshot = await local.load();
      expect(snapshot.inList(id), hasLength(3));
      expect(snapshot.summaries.values.every((s) => s.tags.isNotEmpty), isTrue);
      expect(fixture.comics['remote'], hasLength(3));
      expect(fixture.calls.map((c) => c.args), [
        {'folderId': 'remote', 'page': 1},
        {'folderId': 'remote', 'page': 2},
      ]);
    },
  );

  test('Conversion failures, duplicate pages and cancellation leave no partial local data', () async {
    fixture.failSecondPage = true;
    await expectLater(
      network
          .allComics('remote')
          .then(
            (comics) => local.copyToLocal(
              comics.map((c) => c.item).toList(),
              name: 'Failed',
            ),
          ),
      throwsA(isA<SourceException>()),
    );
    expect((await local.load()).lists, isEmpty);
    fixture.failSecondPage = false;
    fixture.duplicatePage = true;
    await expectLater(
      network.allComics('remote'),
      throwsA(isA<SourceException>()),
    );
    fixture.duplicatePage = false;
    fixture.calls.clear();
    await expectLater(
      network.allComics('remote', cancelled: () => true),
      throwsA(isA<SourceException>()),
    );
    expect(fixture.calls, isEmpty);
    expect((await local.load()).comics, isEmpty);
  });
}
