import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/backup_coordinator.dart';
import 'package:oho/data/repositories/backup_repository.dart';

class _Inspection implements BackupInspection {
  _Inspection(this.kind);
  @override
  final BackupKind kind;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repository implements BackupRepository {
  _Repository(this.events);
  final List<String> events;
  bool fail = false;
  Set<String>? comicKeys;
  Set<int>? listIds;
  @override
  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
  }) async {
    events.add('export');
    this.comicKeys = comicKeys;
    this.listIds = listIds;
    return Uint8List.fromList([1, 2]);
  }

  @override
  Future<void> restore(BackupInspection backup, {required bool replace}) async {
    events.add('restore:$replace');
    if (fail) throw StateError('restore failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<String> events;
  late _Repository repository;
  late BackupCoordinator coordinator;
  Object? reloadError;
  Completer<void>? saves;

  setUp(() {
    events = [];
    reloadError = null;
    saves = null;
    repository = _Repository(events);
    coordinator = BackupCoordinator(
      repository,
      waitForPendingSaves: () async {
        events.add('saves');
        await saves?.future;
      },
      restoreSourceDisplays: () async => events.add('displays'),
      reloadSettings: () async {
        events.add('reload');
        if (reloadError != null) throw reloadError!;
      },
      invalidateLazySettings: () => events.add('invalidate'),
    );
  });

  test('export waits for saves and forwards selections', () async {
    saves = Completer();
    final exported = coordinator.export(
      BackupKind.favorites,
      comicKeys: {'comic'},
      listIds: {2},
    );
    await Future<void>.delayed(Duration.zero);
    expect(events, ['saves']);
    saves!.complete();
    expect(await exported, [1, 2]);
    expect(events, ['saves', 'export']);
    expect(repository.comicKeys, {'comic'});
    expect(repository.listIds, {2});
  });

  test('app replacement refreshes in order after restore', () async {
    final result = await coordinator.restore(
      _Inspection(BackupKind.app),
      replace: true,
    );
    expect(result.settingsRefreshError, isNull);
    expect(events, [
      'saves',
      'restore:true',
      'displays',
      'reload',
      'invalidate',
    ]);
  });

  test('reload failure is returned and still invalidates lazy state', () async {
    reloadError = StateError('reload failed');
    final result = await coordinator.restore(
      _Inspection(BackupKind.app),
      replace: true,
    );
    expect(result.settingsRefreshError, same(reloadError));
    expect(events.last, 'invalidate');
  });

  for (final kind in BackupKind.values) {
    for (final replace in [false, true]) {
      if (kind == BackupKind.app && replace) continue;
      test('$kind replace=$replace does not reload preferences', () async {
        await coordinator.restore(_Inspection(kind), replace: replace);
        expect(events, ['saves', 'restore:$replace', 'displays']);
      });
    }
  }

  test('repository failure never refreshes live state', () async {
    repository.fail = true;
    await expectLater(
      coordinator.restore(_Inspection(BackupKind.app), replace: true),
      throwsStateError,
    );
    expect(events, ['saves', 'restore:true']);
  });
}
