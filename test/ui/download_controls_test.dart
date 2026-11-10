import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/downloads/queue.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/downloads/page.dart';
import 'package:oho/ui/downloads/view_model.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'one', title: 'Comic');

class _Queue extends ChangeNotifier implements DownloadQueue {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downloads implements DownloadRepository {
  @override
  final queue = _Queue();
  @override
  final tasks = <DownloadTask>[];
  final paused = <String>[];
  final resumed = <String>[];
  @override
  String? get error => null;
  @override
  bool get networkAllowed => true;
  @override
  bool get wifiOnly => false;

  @override
  Future<void> pause([String? id]) async => paused.add(id!);
  @override
  Future<void> resume([String? id]) async => resumed.add(id!);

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

void main() {
  test('bulk controls act only on tasks in a matching state', () async {
    final repository = _Downloads();
    addTearDown(repository.queue.dispose);
    repository.tasks.addAll(DownloadState.values.map(_task));
    final model = DownloadsViewModel(repository, _comic);
    addTearDown(model.dispose);
    await model.controlAll(true);
    await model.controlAll(false);
    expect(repository.paused, ['queued', 'downloading']);
    expect(repository.resumed, ['paused', 'failed']);
  });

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
      expect(canPause ? repository.paused : repository.resumed, [state.name]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
