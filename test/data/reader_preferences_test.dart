import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/domain/reader.dart';

import '../helpers/memory_preferences.dart';

void main() {
  test('missing, legacy and invalid settings use gesture defaults', () {
    for (final json in <Map<String, dynamic>>[
      {},
      {'mode': 'continuous', 'preloadPages': 5},
      {'tapToTurn': 'true', 'doubleTapZoom': 0, 'longPressZoom': 1},
    ]) {
      final settings = ReaderSettings.fromJson(json);
      expect(settings.tapToTurn, isFalse);
      expect(settings.doubleTapZoom, isTrue);
      expect(settings.longPressZoom, isFalse);
    }
  });

  test('gesture choices persist independently through other updates', () async {
    final store = MemoryPreferences();
    final preferences = await ReaderPreferences.load(store: store);
    addTearDown(preferences.dispose);
    preferences.setTapToTurn(true);
    preferences.setDoubleTapZoom(false);
    preferences.setLongPressZoom(true);
    preferences.setMode(ReadingMode.continuous);
    await preferences.setPreloadPages(7);
    final restored = await ReaderPreferences.load(store: store);
    addTearDown(restored.dispose);
    expect(restored.settings.tapToTurn, isTrue);
    expect(restored.settings.doubleTapZoom, isFalse);
    expect(restored.settings.longPressZoom, isTrue);
    expect(restored.settings.mode, ReadingMode.continuous);
    expect(restored.settings.preloadPages, 7);
    expect(
      jsonDecode(store.strings[ReaderPreferences.storageKey]!),
      restored.settings.toJson(),
    );
    await preferences.setTapToTurn(false);
    await preferences.setLongPressZoom(false);
    await preferences.setDoubleTapZoom(true);
    expect(preferences.settings.tapToTurn, isFalse);
    expect(preferences.settings.doubleTapZoom, isTrue);
    expect(preferences.settings.longPressZoom, isFalse);
    expect(preferences.settings.mode, ReadingMode.continuous);
    expect(preferences.settings.preloadPages, 7);
  });
}
