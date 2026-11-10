import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/downloads/queue.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/comics/annotations.dart';
import 'package:oho/ui/downloads/progress.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/downloads/page.dart';
import 'package:oho/ui/downloads/view_model.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'one', title: 'Comic');
const _other = ComicSummary(sourceId: 'site', id: 'two', title: 'Other');

class _Queue extends ChangeNotifier implements DownloadQueue {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downloads implements DownloadRepository {
  @override
  final queue = _Queue();
  @override
  final tasks = <DownloadTask>[];
  final paused = <String?>[];
  final resumed = <String?>[];
  String? queueError;
  final controlledComics = <(String, bool)>[];
  List<String>? comicOrder;
  List<String>? chapterOrder;

  @override
  Future<Uint8List?> cover(ChapterDownloadInfo content) async => null;
  @override
  Future<void> controlComic(ComicIdentity comic, {required bool pause}) async {
    controlledComics.add((comic.key, pause));
  }

  @override
  Future<void> reorderComics(List<String> keys) async => comicOrder = keys;
  @override
  Future<void> reorderChapters(ComicIdentity comic, List<String> ids) async =>
      chapterOrder = ids;
  @override
  String? get error => queueError;
  @override
  bool get networkAllowed => true;
  @override
  bool get wifiOnly => false;

  @override
  Future<void> pause([String? id]) async => paused.add(id);
  @override
  Future<void> resume([String? id]) async => resumed.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DownloadTask _task(DownloadState state) => DownloadTask(
  ChapterDownloadInfo(
    state.name,
    _comic,
    ChapterInfo(id: state.name, title: state.name, order: state.index),
    10,
  ),
  state,
);

Future<void> _dragFirstToLast(WidgetTester tester) async {
  final handles = find.byIcon(Icons.drag_handle);
  final start = tester.getCenter(handles.first);
  final distance = tester.getCenter(handles.last).dy - start.dy;
  final gesture = await tester.startGesture(start);
  await tester.pump(const Duration(seconds: 1));
  expect(find.text('拖动排序'), findsNothing);
  await gesture.moveBy(const Offset(0, 24));
  await tester.pump();
  for (var step = 0; step < 10; step++) {
    await gesture.moveBy(Offset(0, distance / 10));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  for (final state in [DownloadState.queued, DownloadState.downloading]) {
    testWidgets('stopped queue can resume from committed $state state', (
      tester,
    ) async {
      final repository = _Downloads()..queueError = 'Download stopped';
      repository.tasks.add(_task(state));
      addTearDown(repository.queue.dispose);
      final model = DownloadsViewModel(repository, null);
      addTearDown(model.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadsViewModelProvider(null).overrideWithValue(model),
            sourceNamesProvider.overrideWithValue({'site': 'Site'}),
          ],
          child: const MaterialApp(home: DownloadsPage()),
        ),
      );
      final button = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == '全部继续',
        ),
      );
      expect(button.onPressed, isNotNull);
      await tester.tap(find.byTooltip('全部继续'));
      await tester.pump();
      expect(repository.resumed, [null]);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('comic rows show aggregate progress and scoped controls', (
    tester,
  ) async {
    final repository = _Downloads();
    addTearDown(repository.queue.dispose);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repository.tasks.addAll([
      _task(DownloadState.downloading)..update(completed: 4),
      _task(DownloadState.paused)..update(completed: 2),
      DownloadTask(
        ChapterDownloadInfo(
          'other',
          _other,
          const ChapterInfo(id: 'other', title: 'Other', order: 0),
          10,
        ),
        DownloadState.paused,
      ),
    ]);
    final model = DownloadsViewModel(repository, null);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadsViewModelProvider(null).overrideWithValue(model),
          sourceNamesProvider.overrideWithValue({'site': 'Site'}),
          comicAnnotationsProvider.overrideWithValue(
            ComicAnnotations(
              favorites: const FavoritesSnapshot(),
              history: const [],
              loading: false,
            ),
          ),
        ],
        child: const MaterialApp(home: DownloadsPage()),
      ),
    );
    await tester.pump();
    expect(find.textContaining('整本画廊'), findsNothing);
    expect(find.textContaining('章待完成'), findsNothing);
    expect(find.byType(DownloadProgressBar), findsNWidgets(2));
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      0.3,
    );
    await tester.tap(find.byTooltip('暂停漫画'));
    await tester.pump();
    expect(repository.controlledComics, [(_comic.identity.key, true)]);
    for (final task in repository.tasks) {
      task.update(state: DownloadState.paused);
    }
    repository.queue.notifyListeners();
    await tester.pump();
    await tester.tap(find.byTooltip('开始漫画').first);
    await tester.pump();
    expect(repository.controlledComics.last, (_comic.identity.key, false));
    await _dragFirstToLast(tester);
    expect(repository.comicOrder, [_other.identity.key, _comic.identity.key]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('chapter reorder uses queue order across chapter groups', (
    tester,
  ) async {
    final repository = _Downloads();
    addTearDown(repository.queue.dispose);
    repository.tasks.addAll([
      _task(DownloadState.paused),
      _task(DownloadState.queued),
      _task(DownloadState.failed),
    ]);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final task in repository.tasks) {
      task.update(
        content: ChapterDownloadInfo(
          task.id,
          _comic,
          ChapterInfo(
            id: task.id,
            title: task.id,
            order: task.content.chapter.order,
            groupId: task.id,
            group: 'Volume ${task.id}',
          ),
          10,
        ),
      );
    }
    final model = DownloadsViewModel(repository, _comic);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadsViewModelProvider(_comic).overrideWithValue(model),
          sourceNamesProvider.overrideWithValue({'site': 'Site'}),
        ],
        child: const MaterialApp(home: DownloadsPage(comic: _comic)),
      ),
    );
    expect(model.contents.map((content) => content.id), [
      'paused',
      'queued',
      'failed',
    ]);
    await _dragFirstToLast(tester);
    expect(repository.chapterOrder, ['queued', 'failed', 'paused']);
    await tester.tap(find.byTooltip('继续或重试').first);
    await tester.pump();
    expect(repository.resumed, ['paused']);
    expect(find.byType(ReorderableDragStartListener), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'comic reorder preserves chapter order and uses final drop indices',
    () async {
      const other = ComicSummary(sourceId: 'site', id: 'two', title: 'Other');
      final repository = _Downloads();
      addTearDown(repository.queue.dispose);
      repository.tasks.addAll([
        _task(DownloadState.paused),
        DownloadTask(
          ChapterDownloadInfo(
            'other',
            other,
            const ChapterInfo(id: 'other', title: 'Other', order: -1),
            10,
          ),
          DownloadState.paused,
        ),
      ]);
      final model = DownloadsViewModel(repository, null);
      addTearDown(model.dispose);
      expect(
        model.comicGroups.first.first.comic.identity.key,
        _comic.identity.key,
      );
      await model.reorderComics(0, 1);
      expect(repository.comicOrder, [other.identity.key, _comic.identity.key]);
    },
  );

  test(
    'bulk controls delegate one operation scoped to the current comic',
    () async {
      final repository = _Downloads();
      addTearDown(repository.queue.dispose);
      repository.tasks.addAll(DownloadState.values.map(_task));
      final model = DownloadsViewModel(repository, _comic);
      addTearDown(model.dispose);
      await model.controlAll(true);
      await model.controlAll(false);
      expect(repository.controlledComics, [
        (_comic.identity.key, true),
        (_comic.identity.key, false),
      ]);
      expect(repository.paused, isEmpty);
      expect(repository.resumed, isEmpty);
    },
  );

  for (final state in DownloadState.values) {
    testWidgets('bulk buttons reflect $state tasks', (tester) async {
      final repository = _Downloads();
      addTearDown(repository.queue.dispose);
      repository.tasks.add(_task(state));
      final model = DownloadsViewModel(repository, _comic);
      addTearDown(model.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadsViewModelProvider(_comic).overrideWith((ref) => model),
            sourceNamesProvider.overrideWithValue({'site': 'Site'}),
          ],
          child: const MaterialApp(home: DownloadsPage(comic: _comic)),
        ),
      );
      final canPause =
          state == DownloadState.queued || state == DownloadState.downloading;
      final pause = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == '全部暂停',
        ),
      );
      final resume = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == '全部继续',
        ),
      );
      expect(pause.onPressed != null, canPause);
      expect(resume.onPressed != null, !canPause);
      await tester.tap(find.byTooltip(canPause ? '全部暂停' : '全部继续'));
      await tester.pump();
      expect(repository.controlledComics, [(_comic.identity.key, canPause)]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
