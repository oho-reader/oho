import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/preferences/reader.dart';
import 'package:oho/preferences/reader_settings.dart';
import 'package:oho/io/preferences/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<ReaderPreferences> createReaderPreferences({
  ReaderSettings settings = const ReaderSettings(),
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({
        ReaderSettingsStorage.key: jsonEncode(settings.toJson()),
      });
  final preferences = await ReaderPreferences.load(
    ReaderSettingsStorage(SharedPreferencesAsync()),
  );
  addTearDown(preferences.dispose);
  return preferences;
}
