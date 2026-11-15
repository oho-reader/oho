import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/image_favorites_repository.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/images/favorite_images.dart';
import 'package:oho/data/stores/image_favorites_store.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/image_favorite.dart';

import '../../helpers/memory_preferences.dart';

final _png = Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 3)));
ImageFavorite _favorite({String source = 'source', int page = 39}) =>
    ImageFavorite(
      comic: ComicSummary(sourceId: source, id: 'comic', title: 'Comic X'),
      chapterId: 'chapter-2',
      chapterTitle: 'Chapter 2',
      pageIndex: page,
      addedAt: DateTime.utc(2026),
    );

class _Chapter implements ChapterContent {
  @override
  String get title => 'Chapter 2';
  @override
  int get pageCount => 50;
  @override
  Future<Uint8List> readPage(int index) async => _png;
}

class _Comics extends ComicRepository {
  int reads = 0;
  Completer<void>? gate;
  bool fail = false;
  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    reads++;
    expect(comic.key, _favorite().comic.identity.key);
    expect(chapterId, 'chapter-2');
    await gate?.future;
    if (fail) throw StateError('Source unavailable');
    return _Chapter();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase database;
  late ImageFavoritesStore store;
  late FavoriteImages files;
  late _Comics comics;
  late ImageFavoritesRepository repository;
  setUp(() async {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final directory = await Directory.systemTemp.createTemp('oho-image-test');
    addTearDown(() => directory.delete(recursive: true));
    store = ImageFavoritesStore(database);
    files = FavoriteImages(directory: directory);
    comics = _Comics();
    repository = ImageFavoritesRepository(store, files, comics);
  });

  test(
    'favorite owns durable bytes, deduplicates, and removes its copy',
    () async {
      final value = _favorite();
      await repository.add(value, () async => _png);
      await repository.add(
        value,
        () async => throw StateError('Must not reread'),
      );
      expect(await repository.watch().first, hasLength(1));
      comics.fail = true;
      expect(await repository.image(value), _png);
      expect(comics.reads, 0);
      await repository.remove(value);
      expect(await repository.watch().first, isEmpty);
      expect(await files.read(value.key), isNull);
    },
  );

  test('failed save leaves no record; imported comics are rejected', () async {
    await expectLater(
      repository.add(_favorite(), () async => Uint8List(0)),
      throwsA(anything),
    );
    expect(await store.watch().first, isEmpty);
    await expectLater(
      repository.add(_favorite(source: 'local'), () async => _png),
      throwsStateError,
    );
    expect(await store.watch().first, isEmpty);
  });

  test(
    'restored metadata fetches by identity and can retry source failure',
    () async {
      final value = _favorite();
      await store.add(value);
      comics.fail = true;
      await expectLater(repository.image(value), throwsStateError);
      expect(await store.watch().first, hasLength(1));
      comics.fail = false;
      expect(await repository.image(value), _png);
      expect(await files.read(value.key), _png);
      expect(comics.reads, 2);
    },
  );

  test('late restore download cannot recreate a removed favorite', () async {
    final value = _favorite();
    await store.add(value);
    comics.gate = Completer<void>();
    final loading = repository.image(value);
    while (comics.reads == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await repository.remove(value);
    comics.gate!.complete();
    await loading;
    expect(await files.read(value.key), isNull);
    expect(await store.watch().first, isEmpty);
  });

  test(
    'favorites backup contains references only, merges and replaces images',
    () async {
      await repository.add(_favorite(), () async => _png);
      final backup = BackupRepository(
        BackupStore(database),
        MemoryPreferences(),
      );
      final bytes = await backup.export(BackupKind.favorites);
      final data = BackupArchive.decode(bytes);
      final rows = (data['data'] as Map)['images'] as List;
      expect(rows, hasLength(1));
      expect(rows.single, _favorite().toJson());
      expect(data.containsKey('sources'), isFalse);
      final inspected = await backup.inspect(Stream.value(bytes));
      expect(inspected.images, 1);
      await store.add(_favorite(page: 0));
      await backup.restore(inspected, replace: false);
      expect(await store.watch().first, hasLength(2));
      await backup.restore(inspected, replace: true);
      expect((await store.watch().first).single.pageIndex, 39);
    },
  );
}
