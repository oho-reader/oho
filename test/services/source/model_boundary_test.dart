import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/source/catalog.dart';

import '../../support/source_fixture.dart';
import '../../support/source_secrets.dart';

class RecordingSourcesModel extends SourcesModel {
  RecordingSourcesModel(super.repository, {super.secrets});
  int installations = 0;
  int stateWrites = 0;
  int disposals = 0;
  @override
  Future<void> save(SourceData row) async {
    installations++;
    await super.save(row);
  }

  @override
  Future<void> saveState(String id, String key, Object? value) async {
    stateWrites++;
    await super.saveState(id, key, value);
  }

  @override
  void dispose() {
    disposals++;
    super.dispose();
  }
}

class TrackedRuntime implements SourceRuntime {
  TrackedRuntime(this.inner);
  final SourceRuntime inner;
  int closes = 0;
  @override
  Map<String, Object?> get description => inner.description;
  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) =>
      inner.invoke(method, args);
  @override
  Future<void> close() async {
    closes++;
    await inner.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('injected runtime uses model persistence and closes every owned handle once', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    final directory = await Directory.systemTemp.createTemp(
      'oho_source_boundary_',
    );
    final repository = SourcesRepository(database);
    final model = RecordingSourcesModel(
      repository,
      secrets: MemorySourceSecrets(),
    );
    final fixture = SourceFixture();
    final runtimes = <TrackedRuntime>[];
    final service = SourceService(
      model,
      directory,
      runtimeFactory: (script, host) async {
        final runtime = TrackedRuntime(await fixture.start(script, host));
        runtimes.add(runtime);
        return runtime;
      },
    );
    addTearDown(() async {
      await service.close();
      await database.close();
      await directory.delete(recursive: true);
    });
    await service.initialize();
    var changes = 0;
    model.addListener(() => changes++);
    await service.install(
      await SourceImport.read(
        'fake.js',
        Stream.value(utf8.encode(sourceFixture)),
      ),
    );
    expect(model.installations, 1);
    expect(model.installed.single.manifest.id, 'example.demo');
    expect(
      model.explore.single.revision,
      model.records.values.single.scriptName,
    );
    expect(() => model.records.clear(), throwsUnsupportedError);
    expect(changes, greaterThan(0));
    final plugin = await service.load('example.demo');
    await plugin.call('onAction', {'key': 'test'});
    expect(model.stateWrites, 1);
    expect(await model.state('example.demo', 'testCount'), 1);
    expect(await repository.state('example.demo', 'testCount'), 1);
    await service.setSetting('example.demo', 'token', 'secret');
    expect(await plugin.settingValue('token'), 'secret');
    final row = await repository.setting('example.demo', 'token');
    expect(row!.secret, isTrue);
    expect(row.valueJson, isNull);
    await service.close();
    await service.close();
    expect(model.disposals, 1);
    expect(runtimes, hasLength(2));
    expect(runtimes.map((runtime) => runtime.closes), everyElement(1));
    await expectLater(
      service.load('example.demo'),
      throwsA(isA<SourceException>()),
    );
  });
}
