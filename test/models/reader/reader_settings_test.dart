import 'package:oho/database/repositories/preferences.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

final class ControlledSettingsStorage extends InMemorySharedPreferencesAsync {
  ControlledSettingsStorage() : super.empty();

  bool failReads = false;
  bool failWrites = false;
  Completer<void>? firstWrite;
  int writes = 0;

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    if (failReads) throw StateError('read failed');
    return super.getPreferences(parameters, options);
  }

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async {
    writes++;
    if (writes == 1) await firstWrite?.future;
    if (failWrites) throw StateError('write failed');
    return super.setString(key, value, options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ReaderSettingsModel> load() async {
    final model = await ReaderSettingsModel.load(
      PreferencesRepository(SharedPreferencesAsync()),
    );
    addTearDown(model.dispose);
    return model;
  }

  test(
    'Missing, malformed and invalid settings fall back without migration',
    () async {
      for (final raw in <Object?>[
        null,
        42,
        'broken json',
        '[]',
        'null',
        jsonEncode({'mode': 'unknown', 'preloadPages': -1}),
        jsonEncode({'mode': 1, 'preloadPages': '5'}),
      ]) {
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.withData({
              ReaderSettingsModel.storageKey: ?raw,
              'other.module': 'untouched',
            });
        final settings = (await load()).settings;
        expect(settings.mode, ReadingMode.leftToRight, reason: '$raw');
        expect(settings.preloadPages, 3, reason: '$raw');
        expect(
          await SharedPreferencesAsync().getString('other.module'),
          'untouched',
        );
      }
    },
  );

  test('Invalid fields fall back independently', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          ReaderSettingsModel.storageKey: jsonEncode({
            'mode': 'rightToLeft',
            'preloadPages': 99,
          }),
        });
    final settings = (await load()).settings;
    expect(settings.mode, ReadingMode.rightToLeft);
    expect(settings.preloadPages, 3);
  });

  test(
    'Choices take effect immediately and restore in a new instance',
    () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final model = await load();
      final pending = model.setMode(ReadingMode.continuous);
      expect(model.settings.mode, ReadingMode.continuous);
      await pending;
      for (var count = 0; count <= ReaderSettings.maxPreloadPages; count++) {
        await model.setPreloadPages(count);
        final restored = await load();
        expect(restored.settings.mode, ReadingMode.continuous);
        expect(restored.settings.preloadPages, count);
      }
      expect(() => model.setPreloadPages(-1), throwsArgumentError);
      expect(() => model.setPreloadPages(11), throwsArgumentError);
    },
  );

  test('Queued snapshots cannot overwrite a newer choice', () async {
    final platform = ControlledSettingsStorage()
      ..firstWrite = Completer<void>();
    SharedPreferencesAsyncPlatform.instance = platform;
    final model = await load();
    final first = model.setMode(ReadingMode.rightToLeft);
    await Future<void>.delayed(Duration.zero);
    final second = model.setPreloadPages(5);
    expect(model.settings.preloadPages, 5);
    expect(platform.writes, 1);
    platform.firstWrite!.complete();
    await Future.wait([first, second]);
    final restored = (await load()).settings;
    expect(restored.mode, ReadingMode.rightToLeft);
    expect(restored.preloadPages, 5);
  });

  test(
    'Failed reads use defaults; failed writes retain choices and can recover',
    () async {
      final platform = ControlledSettingsStorage()..failReads = true;
      SharedPreferencesAsyncPlatform.instance = platform;
      final model = await load();
      expect(model.settings.mode, ReadingMode.leftToRight);
      expect(model.errorMessage, contains('读取'));
      platform.failWrites = true;
      await model.setMode(ReadingMode.rightToLeft);
      expect(model.settings.mode, ReadingMode.rightToLeft);
      expect(model.errorMessage, contains('未能保存'));
      platform.failReads = false;
      platform.failWrites = false;
      await model.setPreloadPages(1);
      expect(model.errorMessage, isNull);
      final restored = (await load()).settings;
      expect(restored.mode, ReadingMode.rightToLeft);
      expect(restored.preloadPages, 1);
    },
  );

  testWidgets('Storage failures are visible in the application', (
    tester,
  ) async {
    final platform = ControlledSettingsStorage()..failReads = true;
    SharedPreferencesAsyncPlatform.instance = platform;
    final model = await load();
    await tester.pumpWidget(OhoApp(readerSettings: model));
    await tester.pump();
    expect(find.text('读取阅读器设置失败，已使用默认设置'), findsOneWidget);
    platform.failWrites = true;
    await model.setMode(ReadingMode.continuous);
    await tester.pumpAndSettle();
    expect(find.text('未能保存阅读器设置，重启后可能丢失'), findsOneWidget);
    expect(model.settings.mode, ReadingMode.continuous);
    expect(tester.takeException(), isNull);
  });
}
