import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/explore_repository.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/explore/explore_home_view_model.dart';

final _entry = SourceExplore(
  const SourceManifest({'id': 'site', 'name': 'Site'}),
  {'id': 'home', 'title': 'Home', 'target': <String, Object?>{}},
  'revision',
);
final _cached = [
  ExploreSection('site', {'id': 'old', 'title': 'Old', 'comics': []}),
];
final _fresh = [
  ExploreSection('site', {'id': 'new', 'title': 'New', 'comics': []}),
];

class _Repository implements ExploreRepository {
  List<ExploreSection>? cached;
  bool stale = true;
  bool disposed = false;
  int requests = 0;
  Completer<List<ExploreSection>> pending = Completer();

  @override
  List<ExploreSection>? cachedHome(SourceExplore entry) => cached;
  @override
  bool homeStale(SourceExplore entry) => stale;
  @override
  Future<List<ExploreSection>> getHome(SourceExplore entry) {
    requests++;
    return pending.future;
  }

  @override
  void dispose() => disposed = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'cached data survives refresh, overlap and failure; retry replaces it',
    () async {
      final repository = _Repository()..cached = _cached;
      final model = ExploreHomeViewModel(repository, _entry);
      addTearDown(model.dispose);
      final refresh = model.refreshIfStale();
      expect(model.sections, same(_cached));
      expect(model.loading, isTrue);
      await model.refresh();
      expect(repository.requests, 1);
      final error = StateError('offline');
      repository.pending.completeError(error);
      await refresh;
      expect(model.sections, same(_cached));
      expect(model.error, same(error));
      expect(model.loading, isFalse);
      repository.pending = Completer();
      final retry = model.refresh();
      expect(model.error, isNull);
      repository.pending.complete(_fresh);
      await retry;
      expect(model.sections, same(_fresh));
    },
  );

  test('fresh cached data does not request a refresh', () async {
    final repository = _Repository()
      ..cached = _cached
      ..stale = false;
    final model = ExploreHomeViewModel(repository, _entry);
    addTearDown(model.dispose);
    await model.refreshIfStale();
    expect(repository.requests, 0);
  });

  for (final fail in [false, true]) {
    test(
      'disposal ignores late ${fail ? 'errors' : 'results'} and borrows repository',
      () async {
        final repository = _Repository()..cached = _cached;
        final model = ExploreHomeViewModel(repository, _entry);
        var notifications = 0;
        model.addListener(() => notifications++);
        final refresh = model.refresh();
        expect(notifications, 1);
        model.dispose();
        if (fail) {
          repository.pending.completeError(StateError('late'));
        } else {
          repository.pending.complete(_fresh);
        }
        await refresh;
        expect(notifications, 1);
        expect(model.sections, same(_cached));
        expect(model.error, isNull);
        expect(repository.disposed, isFalse);
        await model.refresh();
        expect(repository.requests, 1);
      },
    );
  }
}
