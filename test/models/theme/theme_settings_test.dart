import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../reader/reader_settings_test.dart' show ControlledSettingsStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ThemeSettingsModel> load() async {
    final model = await ThemeSettingsModel.load();
    addTearDown(model.dispose);
    return model;
  }

  test(
    'Missing and invalid settings use system mode and pastel pink',
    () async {
      for (final raw in <Object?>[
        null,
        42,
        'broken',
        '[]',
        jsonEncode({'mode': 'unknown', 'palette': 'unknown'}),
      ]) {
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.withData({
              ThemeSettingsModel.storageKey: ?raw,
              'other.module': 'untouched',
            });
        final model = await load();
        expect(model.mode, ThemeAppearance.system);
        expect(model.palette, ThemePalette.pink);
        expect(
          await SharedPreferencesAsync().getString('other.module'),
          'untouched',
        );
      }
    },
  );

  test(
    'Every mode updates immediately and restores with the selected palette',
    () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final model = await load();
      for (final mode in ThemeAppearance.values) {
        final saving = model.setMode(mode);
        expect(model.mode, mode);
        await saving;
        expect((await load()).mode, mode);
        expect(
          jsonDecode(
            (await SharedPreferencesAsync().getString(
              ThemeSettingsModel.storageKey,
            ))!,
          ),
          {'mode': mode.name, 'palette': 'pink'},
        );
      }
    },
  );

  test('Queued writes preserve the latest mode and palette', () async {
    final platform = ControlledSettingsStorage()
      ..firstWrite = Completer<void>();
    SharedPreferencesAsyncPlatform.instance = platform;
    final model = await load();
    final first = model.setMode(ThemeAppearance.dark);
    await Future<void>.delayed(Duration.zero);
    final second = model.setPalette(ThemePalette.blue);
    expect(model.mode, ThemeAppearance.dark);
    expect(model.palette, ThemePalette.blue);
    platform.firstWrite!.complete();
    await Future.wait([first, second]);
    final restored = await load();
    expect(restored.mode, ThemeAppearance.dark);
    expect(restored.palette, ThemePalette.blue);
  });

  test('Every preset and dynamic color choice survives reload', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final model = await load();
    for (final palette in ThemePalette.values) {
      final saving = model.setPalette(palette);
      expect(model.palette, palette);
      await saving;
      expect((await load()).palette, palette);
    }
  });

  test('Invalid appearance and palette fall back independently', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          ThemeSettingsModel.storageKey: jsonEncode({
            'mode': 'dark',
            'palette': 'unknown',
          }),
        });
    final model = await load();
    expect(model.mode, ThemeAppearance.dark);
    expect(model.palette, ThemePalette.pink);
  });

  test('Storage failures retain choices and recover', () async {
    final platform = ControlledSettingsStorage()..failReads = true;
    SharedPreferencesAsyncPlatform.instance = platform;
    final model = await load();
    expect(model.errorMessage, contains('读取'));
    platform.failWrites = true;
    await model.setMode(ThemeAppearance.dark);
    expect(model.mode, ThemeAppearance.dark);
    expect(model.errorMessage, contains('未能保存'));
    platform.failReads = false;
    platform.failWrites = false;
    await model.setMode(ThemeAppearance.light);
    expect(model.errorMessage, isNull);
    expect((await load()).mode, ThemeAppearance.light);
  });
}
