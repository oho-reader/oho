import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/preferences/reader/preferences.dart';
import 'package:oho/preferences/reader/settings.dart';
import 'package:oho/preferences/reader/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

final class ControlledPreferences extends InMemorySharedPreferencesAsync {
  ControlledPreferences() : super.empty();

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

  ReaderSettingsStore store() => ReaderSettingsStore(SharedPreferencesAsync());

  Future<ReaderPreferences> load() async {
    final preferences = await ReaderPreferences.load(store());
    addTearDown(preferences.dispose);
    return preferences;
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
              ReaderSettingsStore.key: ?raw,
              'other.module': 'untouched',
            });
        final settings = await store().read();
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
          ReaderSettingsStore.key: jsonEncode({
            'mode': 'rightToLeft',
            'preloadPages': 99,
          }),
        });
    final settings = await store().read();
    expect(settings.mode, ReadingMode.rightToLeft);
    expect(settings.preloadPages, 3);
  });

  test(
    'Choices take effect immediately and restore in a new instance',
    () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final preferences = await load();
      final pending = preferences.setMode(ReadingMode.continuous);
      expect(preferences.settings.mode, ReadingMode.continuous);
      await pending;
      for (var count = 0; count <= ReaderSettings.maxPreloadPages; count++) {
        await preferences.setPreloadPages(count);
        final restored = await load();
        expect(restored.settings.mode, ReadingMode.continuous);
        expect(restored.settings.preloadPages, count);
      }
      expect(() => preferences.setPreloadPages(-1), throwsArgumentError);
      expect(() => preferences.setPreloadPages(11), throwsArgumentError);
    },
  );

  test('Queued snapshots cannot overwrite a newer choice', () async {
    final platform = ControlledPreferences()..firstWrite = Completer<void>();
    SharedPreferencesAsyncPlatform.instance = platform;
    final preferences = await load();
    final first = preferences.setMode(ReadingMode.rightToLeft);
    await Future<void>.delayed(Duration.zero);
    final second = preferences.setPreloadPages(5);
    expect(preferences.settings.preloadPages, 5);
    expect(platform.writes, 1);
    platform.firstWrite!.complete();
    await Future.wait([first, second]);
    final restored = await store().read();
    expect(restored.mode, ReadingMode.rightToLeft);
    expect(restored.preloadPages, 5);
  });

  test(
    'Failed reads use defaults; failed writes retain choices and can recover',
    () async {
      final platform = ControlledPreferences()..failReads = true;
      SharedPreferencesAsyncPlatform.instance = platform;
      final preferences = await load();
      expect(preferences.settings.mode, ReadingMode.leftToRight);
      expect(preferences.errorMessage, contains('读取'));
      platform.failWrites = true;
      await preferences.setMode(ReadingMode.rightToLeft);
      expect(preferences.settings.mode, ReadingMode.rightToLeft);
      expect(preferences.errorMessage, contains('未能保存'));
      platform.failReads = false;
      platform.failWrites = false;
      await preferences.setPreloadPages(1);
      expect(preferences.errorMessage, isNull);
      final restored = await store().read();
      expect(restored.mode, ReadingMode.rightToLeft);
      expect(restored.preloadPages, 1);
    },
  );

  testWidgets('Storage failures are visible in the application', (
    tester,
  ) async {
    final platform = ControlledPreferences()..failReads = true;
    SharedPreferencesAsyncPlatform.instance = platform;
    final preferences = await load();
    await tester.pumpWidget(OhoApp(preferences: preferences));
    await tester.pump();
    expect(find.text('读取阅读器设置失败，已使用默认设置'), findsOneWidget);
    platform.failWrites = true;
    await preferences.setMode(ReadingMode.continuous);
    await tester.pumpAndSettle();
    expect(find.text('未能保存阅读器设置，重启后可能丢失'), findsOneWidget);
    expect(preferences.settings.mode, ReadingMode.continuous);
    expect(tester.takeException(), isNull);
  });
}
