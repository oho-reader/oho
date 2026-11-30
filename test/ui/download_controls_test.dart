import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/downloads/downloads_page.dart';
import 'package:oho/ui/downloads/download_progress.dart';
import 'package:oho/ui/downloads/downloads_view_model.dart';

import '../helpers/reorder.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'one', title: 'Comic');
const _other = ComicSummary(sourceId: 'site', id: 'two', title: 'Other');

class _Downloads extends ChangeNotifier implements DownloadRepository {
  @override
  final tasks = <DownloadTask>[];
  final published = <ChapterDownloadInfo>[];
  @override
  List<ChapterDownloadInfo> get chapters => published;
  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) => published
      .where((chapter) => chapter.comic.identity.key == comic.key)
      .toList();
  final paused = <String?>[];
  final resumed = <String?>[];
  final cancelled = <String>[];
  final controlledComics = <(String, bool)>[];
  String? queueError;
  bool online = true;

  int coverReads = 0;
  Completer<void>? reorderGate;
  final comicOrders = <List<String>>[];
  final chapterOrders = <(String, List<String>)>[];

  @override
  Future<void> reorderComics(List<String> keys) async {
    comicOrders.add(List.of(keys));
    await reorderGate?.future;
    final remaining = <String, List<DownloadTask>>{};
    for (final task in tasks) {
      remaining
          .putIfAbsent(task.content.comic.identity.key, () => [])
          .add(task);
    }
    final ordered = [
      for (final key in keys) ...?remaining.remove(key),
      ...remaining.values.expand((group) => group),
    ];
    tasks
      ..clear()
      ..addAll(ordered);
    notifyListeners();
  }

  @override
  Future<void> reorderChapters(ComicIdentity comic, List<String> ids) async {
    chapterOrders.add((comic.key, List.of(ids)));
    await reorderGate?.future;
    final selected = {
      for (final task in tasks)
        if (task.content.comic.identity.key == comic.key) task.id: task,
    };
    final ordered = [
      for (final id in ids) ?selected.remove(id),
      ...selected.values,
    ].iterator;
    for (var i = 0; i < tasks.length; i++) {
      if (tasks[i].content.comic.identity.key == comic.key) {
        ordered.moveNext();
        tasks[i] = ordered.current;
      }
    }
    notifyListeners();
  }

  @override
  bool ownsCover(ComicIdentity comic) =>
      forComic(comic).isNotEmpty ||
      tasks.any((task) => task.content.comic.identity.key == comic.key);
  @override
  int coverVersion(ComicIdentity comic) => 0;
  @override
  Future<Uint8List?> coverFor(ComicIdentity comic) async {
    coverReads++;
    return null;
  }

  @override
  Future<Uint8List?> cover(ChapterDownloadInfo content) async {
    coverReads++;
    return null;
  }

  @override
  Future<void> controlComic(ComicIdentity comic, {required bool pause}) async {
    controlledComics.add((comic.key, pause));
  }

  @override
  String? get error => queueError;
  @override
  bool get networkAllowed => online;
  @override
  bool get wifiOnly => false;
  @override
  Future<void> pause([String? id]) async => paused.add(id);
  @override
  Future<void> resume([String? id]) async => resumed.add(id);
  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
    tasks.removeWhere((task) => task.id == id);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DownloadTask _task(DownloadState state, {ComicSummary comic = _comic}) =>
    DownloadTask(
      ChapterDownloadInfo(
        '${comic.id}-${state.name}',
        comic,
        ChapterInfo(
          id: state.name,
          title: state.name,
          order: state.index,
          group: 'Hidden group',
        ),
        10,
      ),
      state,
    );

Future<void> _mount(
  WidgetTester tester,
  _Downloads repository, {
  ComicSummary? comic,
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(repository.dispose);
  final root = DownloadsViewModel(repository, null);
  final chapters = DownloadsViewModel(repository, _comic);
  addTearDown(root.dispose);
  addTearDown(chapters.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        downloadRepositoryProvider.overrideWithValue(repository),
        downloadsViewModelProvider(null).overrideWithValue(root),
        downloadsViewModelProvider(_comic).overrideWithValue(chapters),
      ],
      child: MaterialApp(home: DownloadsPage(comic: comic)),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectFullWidthProgress(WidgetTester tester, {required double left}) {
  final bars = find.byType(LinearProgressIndicator);
  for (var i = 0; i < bars.evaluate().length; i++) {
    final rect = tester.getRect(bars.at(i));
    expect(rect.left, left);
    expect(rect.right, 308);
    final label = tester.getRect(find.byType(DownloadProgressBar).at(i));
    expect(rect.bottom, label.bottom);
  }
  expect(find.byType(ReorderableListView), findsOneWidget);
  expect(find.byType(ReorderableDragStartListener), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  for (final chapterScope in [false, true]) {
    test(
      'pending ${chapterScope ? 'chapter' : 'comic'} order tolerates queue changes and disposal',
      () async {
        final repository = _Downloads()..reorderGate = Completer<void>();
        final first = _task(DownloadState.paused);
        final second = _task(
          DownloadState.failed,
          comic: chapterScope ? _comic : _other,
        );
        repository.tasks.addAll([first, second]);
        final model = DownloadsViewModel(
          repository,
          chapterScope ? _comic : null,
        );
        final ids = chapterScope
            ? [second.id, first.id]
            : [_other.identity.key, _comic.identity.key];
        final pending = model.reorder(ids);
        expect(model.reordering, isTrue);
        final added = _task(DownloadState.queued);
        repository.tasks
          ..remove(first)
          ..add(added);
        repository.notifyListeners();
        if (chapterScope) {
          expect(model.tasks.map((task) => task.id), [second.id, added.id]);
        } else {
          expect(
            model.comicGroups.map((group) => group.first.comic.identity.key),
            ids,
          );
        }
        // A second gesture cannot start another persistence operation.
        await model.reorder(ids.reversed.toList());
        expect(
          repository.comicOrders.length + repository.chapterOrders.length,
          1,
        );
        model.dispose();
        repository.reorderGate!.complete();
        await pending;
        repository.dispose();
      },
    );
  }

  testWidgets('comic rows reorder on long press without opening chapters', (
    tester,
  ) async {
    final repository = _Downloads()..reorderGate = Completer<void>();
    repository.tasks.addAll([
      _task(DownloadState.downloading),
      _task(DownloadState.paused, comic: _other),
    ]);
    await _mount(tester, repository);
    await holdAndDragRow(tester, find.text('Comic'), 180);
    expect(repository.comicOrders.single, [
      _other.identity.key,
      _comic.identity.key,
    ]);
    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Other')).dy,
      lessThan(tester.getTopLeft(find.text('Comic')).dy),
    );
    // Progress updates while persistence is pending must retain the preview order.
    repository.notifyListeners();
    await tester.pump();
    expect(
      tester.getTopLeft(find.text('Other')).dy,
      lessThan(tester.getTopLeft(find.text('Comic')).dy),
    );
    repository.reorderGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.tasks.first.content.comic, _other);
    expect(repository.tasks.last.state, DownloadState.downloading);
    expect(repository.coverReads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('completed chapters can reorder without affecting other comics', (
    tester,
  ) async {
    final repository = _Downloads();
    repository.tasks.addAll([
      _task(DownloadState.completed),
      _task(DownloadState.paused, comic: _other),
      _task(DownloadState.paused),
    ]);
    await _mount(tester, repository, comic: _comic);
    await holdAndDragRow(tester, find.text('completed'), 160);
    expect(repository.chapterOrders.single.$1, _comic.identity.key);
    expect(repository.chapterOrders.single.$2, ['one-paused', 'one-completed']);
    expect(repository.tasks.map((task) => task.id), [
      'one-paused',
      'two-paused',
      'one-completed',
    ]);
    expect(repository.tasks.last.state, DownloadState.completed);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed reorders restore the order and permit retry', (
    tester,
  ) async {
    final repository = _Downloads()..reorderGate = Completer<void>();
    repository.tasks.addAll([
      _task(DownloadState.paused),
      _task(DownloadState.paused, comic: _other),
    ]);
    await _mount(tester, repository);
    await holdAndDragRow(tester, find.text('Comic'), 180);
    repository.reorderGate!.completeError(StateError('Save failed'));
    await tester.pumpAndSettle();
    expect(find.text('操作失败，请重试'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Comic')).dy,
      lessThan(tester.getTopLeft(find.text('Other')).dy),
    );
    repository.reorderGate = null;
    await holdAndDragRow(tester, find.text('Comic'), 180);
    expect(repository.tasks.first.content.comic, _other);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('holding download controls never starts a reorder', (
    tester,
  ) async {
    final repository = _Downloads();
    repository.tasks.addAll([
      _task(DownloadState.paused),
      _task(DownloadState.paused, comic: _other),
    ]);
    await _mount(tester, repository);
    for (final tooltip in ['继续漫画', '取消漫画下载']) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byTooltip(tooltip).first),
      );
      await tester.pump(const Duration(seconds: 1));
      await gesture.moveBy(const Offset(0, 180));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(repository.comicOrders, isEmpty);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final state in [DownloadState.queued, DownloadState.downloading]) {
    testWidgets('stopped queue offers one recovery action for $state', (
      tester,
    ) async {
      final repository = _Downloads()..queueError = 'Download stopped';
      repository.tasks.add(_task(state));
      await _mount(tester, repository);
      expect(find.byTooltip('全部暂停'), findsNothing);
      await tester.tap(find.byTooltip('全部继续'));
      await tester.pump();
      expect(repository.resumed, [null]);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('comic layout keeps progress full width and opens chapter page', (
    tester,
  ) async {
    final repository = _Downloads();
    repository.tasks.addAll([
      _task(DownloadState.downloading)..update(completed: 4),
      _task(DownloadState.paused)..update(completed: 2),
      _task(DownloadState.paused, comic: _other),
    ]);
    await _mount(tester, repository);
    expect(find.byType(ComicCover), findsNWidgets(2));
    expect(find.textContaining('site'), findsNothing);
    expect(find.textContaining('Hidden group'), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      0.3,
    );
    _expectFullWidthProgress(tester, left: 120);
    final pause = find.byTooltip('暂停漫画');
    expect(tester.getSize(pause), const Size(36, 36));
    await tester.tap(pause);
    await tester.pump();
    expect(repository.controlledComics, [(_comic.identity.key, true)]);
    expect(find.byType(DownloadsPage), findsOneWidget);
    for (final task in repository.tasks) {
      task.update(state: DownloadState.paused);
    }
    repository.notifyListeners();
    await tester.pump();
    await tester.tap(find.byTooltip('继续漫画').first);
    await tester.pump();
    expect(repository.controlledComics.last, (_comic.identity.key, false));
    await tester.tap(find.text('Comic'));
    await tester.pumpAndSettle();
    expect(find.text('paused'), findsOneWidget);
    expect(find.text('downloading'), findsOneWidget);
    expect(find.byType(ComicCover), findsNothing);
    _expectFullWidthProgress(tester, left: 12);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('comic status stays active across chapter preparation handoffs', (
    tester,
  ) async {
    final repository = _Downloads();
    repository.tasks.addAll([
      _task(DownloadState.paused),
      _task(DownloadState.queued)..update(state: DownloadState.paused),
      _task(DownloadState.failed),
    ]);
    await _mount(tester, repository);
    final preparing = repository.tasks.take(2).toList();
    for (final task in preparing) {
      task.update(state: DownloadState.queued);
    }
    // Resume prepares each chapter, returning it to queued before the next one.
    for (final task in preparing) {
      for (final state in [
        DownloadState.queued,
        DownloadState.downloading,
        DownloadState.queued,
      ]) {
        task.update(state: state);
        repository.notifyListeners();
        await tester.pump();
        expect(find.text('0 / 30 · 下载中'), findsOneWidget);
        expect(find.textContaining('等待下载'), findsNothing);
        expect(find.byTooltip('暂停漫画'), findsOneWidget);
      }
    }
    repository.online = false;
    repository.notifyListeners();
    await tester.pump();
    expect(find.text('0 / 30 · 等待网络'), findsOneWidget);
    repository.online = true;
    for (final task in preparing) {
      task.update(state: DownloadState.paused);
    }
    repository.tasks.last.update(state: DownloadState.paused);
    repository.notifyListeners();
    await tester.pump();
    expect(find.text('0 / 30 · 已暂停'), findsOneWidget);
    repository.tasks.first.update(state: DownloadState.failed);
    repository.notifyListeners();
    await tester.pump();
    expect(find.text('0 / 30 · 下载失败'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'comic page progress retains published chapters after completion',
    (tester) async {
      final repository = _Downloads();
      final first = _task(DownloadState.downloading)..update(completed: 9);
      final next = _task(DownloadState.queued);
      repository.tasks.addAll([first, next]);
      repository.published.add(
        _task(DownloadState.paused, comic: _other).content,
      );
      await _mount(tester, repository);
      expect(find.text('9 / 20 · 下载中'), findsOneWidget);
      first.update(completed: 10);
      repository.notifyListeners();
      await tester.pump();
      expect(find.text('10 / 20 · 下载中'), findsOneWidget);
      first.update(state: DownloadState.completed);
      repository.published.add(first.content);
      repository.notifyListeners();
      await tester.pump();
      expect(find.text('10 / 20 · 下载中'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.5,
      );
      next.update(state: DownloadState.downloading, completed: 3);
      repository.notifyListeners();
      await tester.pump();
      expect(find.text('13 / 20 · 下载中'), findsOneWidget);
      // A fresh model reconstructs the same counts, not a page-local memory cache.
      final reopened = DownloadsViewModel(repository, null);
      expect(reopened.progress(reopened.comicGroups.single).completed, 13);
      expect(reopened.progress(reopened.comicGroups.single).total, 20);
      reopened.dispose();
      expect(repository.coverReads, 1);
      await tester.tap(find.text('Comic'));
      await tester.pumpAndSettle();
      expect(find.text('10 / 10 · 已完成'), findsOneWidget);
      expect(find.text('3 / 10 · 下载中'), findsOneWidget);
      expect(find.byTooltip('取消任务'), findsOneWidget);
      expect(find.byTooltip('暂停'), findsOneWidget);
      repository.tasks.clear();
      repository.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('暂无下载任务'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('comic cancellation requires confirmation and is scoped', (
    tester,
  ) async {
    final repository = _Downloads();
    repository.tasks.addAll([
      _task(DownloadState.paused),
      _task(DownloadState.failed),
      _task(DownloadState.paused, comic: _other),
    ]);
    await _mount(tester, repository);
    await tester.tap(find.byTooltip('取消漫画下载').first);
    await tester.pumpAndSettle();
    expect(repository.cancelled, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(repository.cancelled, isEmpty);
    await tester.tap(find.byTooltip('取消漫画下载').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '取消下载'));
    await tester.pumpAndSettle();
    expect(repository.cancelled, ['one-paused', 'one-failed']);
    expect(repository.tasks.single.content.comic, _other);
    expect(find.text('Comic'), findsNothing);
    expect(find.text('Other'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'chapter controls preserve queue order, show errors and cancel directly',
    (tester) async {
      final repository = _Downloads();
      repository.tasks.addAll([
        _task(DownloadState.paused),
        _task(DownloadState.queued),
        _task(DownloadState.failed)..update(error: 'Network failure'),
      ]);
      await _mount(tester, repository, comic: _comic);
      expect(find.textContaining('Hidden group'), findsNothing);
      expect(find.text('Network failure'), findsOneWidget);
      expect(find.byType(ComicCover), findsNothing);
      expect(
        tester.getTopLeft(find.text('paused')).dy,
        lessThan(tester.getTopLeft(find.text('queued')).dy),
      );
      _expectFullWidthProgress(tester, left: 12);
      await tester.tap(find.byTooltip('继续或重试').first);
      await tester.tap(find.byTooltip('继续或重试').last);
      await tester.tap(find.byTooltip('暂停'));
      await tester.pump();
      expect(repository.resumed, ['one-paused', 'one-failed']);
      expect(repository.paused, ['one-queued']);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip('取消任务').first);
        await tester.pumpAndSettle();
      }
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('暂无下载任务'), findsOneWidget);
      expect(find.text('Comic'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) => widget is IconButton && widget.tooltip == '全部继续',
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final state in DownloadState.values) {
    testWidgets(
      'one bulk action reflects $state and controls only current comic',
      (tester) async {
        final repository = _Downloads();
        repository.tasks.addAll([
          _task(state),
          _task(DownloadState.queued, comic: _other),
        ]);
        await _mount(tester, repository, comic: _comic);
        final canPause =
            state == DownloadState.queued || state == DownloadState.downloading;
        expect(find.byTooltip(canPause ? '全部继续' : '全部暂停'), findsNothing);
        await tester.tap(find.byTooltip(canPause ? '全部暂停' : '全部继续'));
        await tester.pump();
        expect(repository.controlledComics, [(_comic.identity.key, canPause)]);
        expect(repository.paused, isEmpty);
        expect(repository.resumed, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('completed queue stays on chapter page with empty state', (
    tester,
  ) async {
    final repository = _Downloads()
      ..tasks.add(_task(DownloadState.downloading));
    await _mount(tester, repository, comic: _comic);
    repository.tasks.clear();
    repository.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('暂无下载任务'), findsOneWidget);
    expect(find.text('Comic'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
