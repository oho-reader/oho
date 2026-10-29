import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/home.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'reader_settings_test.dart' show ControlledSettingsStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<HomeSettingsModel> load() async {
    final model = await HomeSettingsModel.load();
    addTearDown(model.dispose);
    return model;
  }

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('Defaults show all cards with thumbnails', () async {
    final settings = await load();
    expect(settings.order, HomeCard.values);
    for (final card in HomeCard.values) {
      expect(settings.isVisible(card), isTrue);
      expect(settings.showsThumbnails(card), isTrue);
    }
  });

  test('Order, visibility and individual thumbnails survive reload', () async {
    final settings = await load();
    await settings.reorder(0, 3);
    await settings.setVisible(HomeCard.downloads, false);
    await settings.setThumbnails(HomeCard.history, false);
    final restored = await load();
    expect(restored.order, [
      HomeCard.readLater,
      HomeCard.downloads,
      HomeCard.localComics,
      HomeCard.history,
    ]);
    expect(restored.isVisible(HomeCard.downloads), isFalse);
    expect(restored.isVisible(HomeCard.history), isTrue);
    expect(restored.showsThumbnails(HomeCard.history), isFalse);
    expect(restored.showsThumbnails(HomeCard.downloads), isTrue);
    await restored.reorder(3, 0);
    expect(restored.order, HomeCard.values);
    for (final card in HomeCard.values) {
      await restored.setVisible(card, false);
    }
    final empty = await load();
    expect(empty.order.where(empty.isVisible), isEmpty);
  });

  test('Malformed settings and duplicate or unknown cards are safe', () async {
    for (final raw in [
      'broken',
      '[]',
      jsonEncode({
        'order': ['downloads', 'unknown', 'downloads'],
        'hidden': ['unknown'],
        'withoutThumbnails': false,
      }),
    ]) {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            HomeSettingsModel.storageKey: raw,
          });
      final settings = await load();
      expect(settings.order.toSet(), HomeCard.values.toSet());
      expect(settings.order, hasLength(4));
      expect(settings.order.where(settings.isVisible), hasLength(4));
    }
  });

  test(
    'Rapid writes preserve latest choices and recover from failure',
    () async {
      final platform = ControlledSettingsStorage()
        ..firstWrite = Completer<void>();
      SharedPreferencesAsyncPlatform.instance = platform;
      final settings = await load();
      final first = settings.setVisible(HomeCard.history, false);
      await Future<void>.delayed(Duration.zero);
      final second = settings.setThumbnails(HomeCard.readLater, false);
      platform.firstWrite!.complete();
      await Future.wait([first, second]);
      final restored = await load();
      expect(restored.isVisible(HomeCard.history), isFalse);
      expect(restored.showsThumbnails(HomeCard.readLater), isFalse);
      platform.failWrites = true;
      await settings.setVisible(HomeCard.history, true);
      expect(settings.errorMessage, contains('未能保存'));
      platform.failWrites = false;
      await settings.setVisible(HomeCard.history, false);
      expect(settings.errorMessage, isNull);
    },
  );
}
