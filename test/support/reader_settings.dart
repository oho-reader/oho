import 'package:oho/database/repositories/preferences.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<ReaderSettingsModel> createReaderSettings({
  ReaderSettings settings = const ReaderSettings(),
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({
        ReaderSettingsModel.storageKey: jsonEncode(settings.toJson()),
      });
  final model = await ReaderSettingsModel.load(
    PreferencesRepository(SharedPreferencesAsync()),
  );
  addTearDown(model.dispose);
  return model;
}
