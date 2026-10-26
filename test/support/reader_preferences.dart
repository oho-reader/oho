import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/preferences/reader/preferences.dart';
import 'package:oho/preferences/reader/settings.dart';
import 'package:oho/preferences/reader/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<ReaderPreferences> createReaderPreferences({
  ReaderSettings settings = const ReaderSettings(),
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({
        ReaderSettingsStore.key: jsonEncode(settings.toJson()),
      });
  final preferences = await ReaderPreferences.load(
    ReaderSettingsStore(SharedPreferencesAsync()),
  );
  addTearDown(preferences.dispose);
  return preferences;
}
