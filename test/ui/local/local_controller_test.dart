import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/local.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/ui/local/local_controller.dart';
import 'package:oho/ui/shared/content_controller.dart';

class ControlledLocalModel extends LocalComicsModel {
  ControlledLocalModel(AppDatabase database)
    : super(LocalCatalogRepository(database));
  final records = StreamController<List<LocalComic>>.broadcast();
  @override
  Stream<List<LocalComic>> watch() => records.stream;
}

class ControlledCatalog extends LocalComicsService {
  ControlledCatalog(AppDatabase database)
    : super(ControlledLocalModel(database), Directory('unused'));

  StreamController<List<LocalComic>> get records =>
      (model as ControlledLocalModel).records;
  final importing = Completer<LocalComic>();
  int imports = 0;

  @override
  Future<LocalComic> importArchive(String name, Stream<List<int>> contents) {
    imports++;
    return importing.future;
  }
}

void main() {
  late AppDatabase database;
  late ControlledCatalog catalog;
  late ProviderContainer container;
  final comic = LocalComic(
    id: 'one',
    title: 'Comic',
    pageCount: 1,
    importedAt: DateTime(2026),
  );

  setUp(() {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    catalog = ControlledCatalog(database);
    container = ProviderContainer(
      retry: (count, error) => null,
      overrides: [localCatalogProvider.overrideWithValue(catalog)],
    );
  });

  tearDown(() async {
    container.dispose();
    await catalog.records.close();
    await database.close();
  });

  test(
    'Import busy state prevents duplicate submissions and clears on success',
    () async {
      container.listen(localControllerProvider, (_, _) {});
      final controller = container.read(localControllerProvider.notifier);
      final pending = controller.importArchive(
        'comic.cbz',
        const Stream.empty(),
      );
      expect(container.read(localControllerProvider), '正在导入…');
      await controller.importArchive('duplicate.cbz', const Stream.empty());
      expect(catalog.imports, 1);
      catalog.importing.complete(comic);
      await pending;
      expect(container.read(localControllerProvider), isNull);
    },
  );

  test(
    'Import failure clears busy state and propagates the original error',
    () async {
      container.listen(localControllerProvider, (_, _) {});
      final pending = container
          .read(localControllerProvider.notifier)
          .importArchive('comic.cbz', const Stream.empty());
      final assertion = expectLater(pending, throwsFormatException);
      catalog.importing.completeError(const FormatException('broken archive'));
      await assertion;
      expect(container.read(localControllerProvider), isNull);
    },
  );

  test('Finishing an import after its page is released does not update disposed state', () async {
    final subscription = container.listen(localControllerProvider, (_, _) {});
    final pending = container
        .read(localControllerProvider.notifier)
        .importArchive('comic.cbz', const Stream.empty());
    subscription.close();
    await container.pump();
    catalog.importing.complete(comic);
    await pending;
  });

  test(
    'Content resolution follows catalog records and dependency replacement',
    () async {
      container.listen(readingContentProvider, (_, _) {});
      catalog.records.add([comic]);
      await container.pump();
      final initial = await container.read(readingContentProvider.future);
      expect(
        initial.cachedChapter(const ComicIdentity.local('one')),
        isNotNull,
      );

      catalog.records.add([]);
      await container.pump();
      final removed = await container.read(readingContentProvider.future);
      expect(removed.cachedChapter(const ComicIdentity.local('one')), isNull);

      final replacement = ControlledCatalog(database);
      addTearDown(replacement.records.close);
      container.updateOverrides([
        localCatalogProvider.overrideWithValue(replacement),
      ]);
      await container.pump();
      catalog.records.add([comic]);
      replacement.records.add([]);
      await container.pump();
      final replaced = await container.read(readingContentProvider.future);
      expect(replaced.cachedChapter(const ComicIdentity.local('one')), isNull);
    },
  );
}
