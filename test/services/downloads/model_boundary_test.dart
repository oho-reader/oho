import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class RecordingModel extends DownloadsModel {
  RecordingModel(super.repository);
  int saves = 0;
  int publications = 0;
  int disposals = 0;
  @override
  Future<void> saveTask(DownloadTask task) async {
    saves++;
    await super.saveTask(task);
  }

  @override
  Future<void> publish(DownloadContent content) async {
    publications++;
    await super.publish(content);
  }

  @override
  void dispose() {
    disposals++;
    super.dispose();
  }
}

class Chapter implements ReadingChapter {
  int reads = 0;
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async {
    reads++;
    return Uint8List.fromList([1]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('service persists through its model and closes without publishing late work', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    final directory = await Directory.systemTemp.createTemp(
      'oho_model_boundary_',
    );
    final repository = DownloadsRepository(database);
    final model = RecordingModel(repository);
    final started = Completer<void>();
    final pending = Completer<ReadingChapter>();
    final chapter = Chapter();
    final service = DownloadService(
      model,
      directory,
      loadChapter: (_, _) {
        started.complete();
        return pending.future;
      },
      validateImage: (_) async {},
    );
    addTearDown(() async {
      if (!pending.isCompleted) pending.complete(chapter);
      await service.close();
      await database.close();
      await directory.delete(recursive: true);
    });
    await service.initialize(monitorNetwork: false);
    var notifications = 0;
    model.addListener(() => notifications++);
    service.updateNetwork(connected: true, wifi: true);
    await service.enqueue(
      const ComicSummary(sourceId: 'source', id: 'comic', title: 'Comic'),
      [const ComicChapter(id: 'chapter', title: 'Chapter', order: 1)],
    );
    await started.future;
    expect(model.tasks.single, same(service.tasks.single));
    expect(model.tasks.single.state, DownloadState.downloading);
    expect((await repository.tasks()).single.state, 'downloading');
    expect(model.saves, greaterThanOrEqualTo(2));
    final beforeClose = notifications;
    var closed = false;
    final closing = service.close().then((_) => closed = true);
    await Future<void>.delayed(Duration.zero);
    expect(closed, isFalse);
    pending.complete(chapter);
    await closing;
    await service.close();
    expect(model.disposals, 1);
    expect(notifications, beforeClose);
    expect(chapter.reads, 0);
    expect(model.publications, 0);
    expect(await repository.chapters(), isEmpty);
    final savedBeforeRejectedCommand = model.saves;
    await expectLater(service.resume(), throwsStateError);
    expect(model.saves, savedBeforeRejectedCommand);
    final restored = DownloadsModel(repository);
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.tasks.single.state, DownloadState.paused);
  });
}
