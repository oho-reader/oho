import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/downloads/downloads.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const comic = ComicSummary(
  sourceId: 'source',
  id: 'comic',
  title: 'Comic',
  tags: [
    ComicTag(kind: 'author', name: 'Artist', group: '作者'),
    ComicTag(kind: 'genre', name: 'Adventure', target: {'tag': 'adventure'}),
  ],
);
const chapter = ComicChapter(id: 'chapter', title: 'Chapter', order: 1);
const id = '0123456789abcdef0123456789abcdef';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase database;
  late DownloadsRepository repository;
  late DownloadsModel model;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    repository = DownloadsRepository(database);
    model = DownloadsModel(repository);
  });
  tearDown(() async {
    model.dispose();
    await database.close();
  });

  test(
    'task state has one owner and invalid progress is rejected atomically',
    () {
      final task = DownloadTask(
        DownloadContent(id, comic, chapter, 2),
        DownloadState.queued,
      );
      model.addTask(task);
      final snapshot = model.tasks;
      model.updateTask(task, state: DownloadState.downloading, completed: 1);
      expect(identical(snapshot.single, model.tasks.single), isTrue);
      expect(snapshot.single.completed, 1);
      expect(snapshot.single.state, DownloadState.downloading);
      expect(() => snapshot.clear(), throwsUnsupportedError);
      expect(
        () => model.updateTask(task, state: DownloadState.failed, completed: 3),
        throwsArgumentError,
      );
      expect(task.state, DownloadState.downloading);
      expect(task.completed, 1);
    },
  );

  test('model stores preferences and atomically publishes durable chapter metadata', () async {
    await model.restore();
    await model.setWifiOnly(false);
    final content = DownloadContent(id, comic, chapter, 2);
    final task = DownloadTask(content, DownloadState.queued);
    model.addTask(task);
    await model.saveTask(task);
    final restored = DownloadsModel(repository);
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.wifiOnly, isFalse);
    expect(restored.tasks.single.state, DownloadState.paused);
    expect(
      restored.tasks.single.content.comic.tags.map((tag) => tag.toJson()),
      comic.tags.map((tag) => tag.toJson()),
    );
    await model.publish(content);
    expect(await repository.tasks(), isEmpty);
    expect((await repository.chapters()).single.id, id);
    await restored.restore();
    expect(restored.tasks, isEmpty);
    expect(restored.chapters.single.key, content.key);
    expect(
      restored.chapters.single.comic.tags.map((tag) => tag.toJson()),
      comic.tags.map((tag) => tag.toJson()),
    );
  });
}
