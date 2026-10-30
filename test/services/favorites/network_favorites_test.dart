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

  test('Capability declaration discovers website folders and reads all pages in server order', () async {
    expect(sources.model.favoriteSources.single.id, 'network.fake');
    final folders = await network.folders();
    expect(folders.first.count, 3);
    expect(folders.last.capabilities, isEmpty);
    final comics = await network.comics(folders.first.id);
    expect(comics.map((c) => c.summary.title), [
      'Remote 1',
      'Remote 2',
      'Remote 3',
    ]);
    expect(comics.first.summary.tags.single.name, 'Tag 1');
    expect(comics.first.addedAt, DateTime.utc(2026, 10, 30));
    expect(
      fixture.calls
          .where((c) => c.method == 'getFavoriteComics')
          .map((c) => c.args['page']),
      [1, 2],
    );
  });

  test('Unsupported order and readonly writes never reach website', () async {
    final folders = await network.folders();
    await expectLater(
      network.reorderFolders(['readonly', 'remote']),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      network.reorderComics(folders.first, ['3', '2', '1']),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      network.add(folders.last, ['1']),
      throwsA(isA<SourceException>()),
    );
    expect(
      fixture.calls.where(
        (c) => c.method.startsWith('reorder') || c.method == 'addFavorite',
      ),
      isEmpty,
    );
  });

  test('Supported custom ordering is written remotely and reread without local overlays', () async {
    fixture.allowOrdering = true;
    final folders = await network.folders();
    await network.reorderComics(folders.first, ['3', '1', '2']);
    expect((await network.comics('remote')).map((c) => c.summary.id), [
      '3',
      '1',
      '2',
    ]);
    await network.reorderFolders(['readonly', 'remote']);
    expect((await network.folders()).map((f) => f.id), ['readonly', 'remote']);
    expect((await local.load()).lists, isEmpty);
  });

  test(
    'Writes mutate website and refreshed folders reflect acknowledged state',
    () async {
      var folder = (await network.folders()).first;
      await network.rename(folder, 'New name');
      expect((await network.folders()).first.name, 'New name');
      await network.remove(folder, ['1']);
      expect((await network.comics(folder.id)).map((c) => c.summary.id), [
        '2',
        '3',
      ]);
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
    'Full conversion copies metadata atomically without changing remote state',
    () async {
      final comics = await network.comics('remote');
      final id = await local.copyToLocal(
        comics.map((c) => c.item).toList(),
        name: 'Copied',
      );
      final snapshot = await local.load();
      expect(snapshot.inList(id), hasLength(3));
      expect(snapshot.summaries.values.every((s) => s.tags.isNotEmpty), isTrue);
      expect(fixture.comics['remote'], hasLength(3));
      expect(
        fixture.calls.where(
          (c) =>
              !{'getFavoriteFolders', 'getFavoriteComics'}.contains(c.method),
        ),
        isEmpty,
      );
    },
  );

  test('Failure, duplicate pages and cancellation never produce partial local data', () async {
    fixture.failSecondPage = true;
    await expectLater(
      network
          .comics('remote')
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
      network.comics('remote'),
      throwsA(isA<SourceException>()),
    );
    fixture.duplicatePage = false;
    await expectLater(
      network.comics('remote', cancelled: () => true),
      throwsA(isA<SourceException>()),
    );
    expect((await local.load()).comics, isEmpty);
  });
}
