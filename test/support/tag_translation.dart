import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:oho/database/repositories/preferences.dart';
import 'package:oho/services/tag_translation/tag_translation.dart';

class TranslationPreferences extends PreferencesRepository {
  TranslationPreferences() : super(_storage());
  static SharedPreferencesAsync _storage() {
    SharedPreferencesAsyncPlatform.instance ??=
        InMemorySharedPreferencesAsync.empty();
    return SharedPreferencesAsync();
  }

  final values = <String, Object>{};
  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }
}

/// Small version-7 db.text.json fixture. No HTML, images or adult content.
Map<String, Object> translationFixture({int version = 7}) => {
  'repo': translationSourceUrl,
  'head': {'sha': 'a' * 40},
  'version': version,
  'data': [
    {
      'namespace': 'rows',
      'frontMatters': {'name': '内容索引'},
      'count': 2,
      'data': {
        'language': {'name': '语言', 'intro': '', 'links': ''},
        'artist': {'name': '艺术家', 'intro': '', 'links': ''},
      },
    },
    {
      'namespace': 'language',
      'frontMatters': {'name': '语言'},
      'count': 1,
      'data': {
        'english': {'name': '英语', 'intro': '', 'links': ''},
      },
    },
    {
      'namespace': 'artist',
      'frontMatters': {'name': '艺术家'},
      'count': 1,
      'data': {
        'english': {'name': '同名作者', 'intro': '', 'links': ''},
      },
    },
  ],
};

class TranslationFakeTransport implements TranslationTransport {
  String release = 'v7.fixture.1';
  Map<String, Object> fixture = translationFixture();
  String? digestOverride;
  int? sizeOverride;
  String assetUrl =
      'https://github.com/EhTagTranslation/Database/releases/download/test/db.text.json';
  bool fail = false;
  bool closed = false;
  bool oversizedStream = false;
  int calls = 0;
  Completer<void>? gate;
  final entered = Completer<void>();

  @override
  Future<Stream<List<int>>> open(Uri uri, CancelToken cancel) async {
    calls++;
    if (!entered.isCompleted) entered.complete();
    if (gate != null) {
      await Future.any([gate!.future, cancel.whenCancel]);
      if (cancel.isCancelled) throw cancel.cancelError!;
    }
    if (fail) throw StateError('offline');
    final bytes = utf8.encode(jsonEncode(fixture));
    if (uri == TranslationDownloader.latest) {
      return Stream.value(
        utf8.encode(
          jsonEncode({
            'tag_name': release,
            'published_at': '2026-10-30T00:00:00Z',
            'assets': [
              {
                'name': 'db.text.json',
                'size': sizeOverride ?? bytes.length,
                'digest': digestOverride ?? 'sha256:${sha256.convert(bytes)}',
                'browser_download_url': assetUrl,
              },
            ],
          }),
        ),
      );
    }
    if (oversizedStream) {
      return Stream.fromIterable(
        List.generate(9, (_) => List.filled(1024 * 1024, 32)),
      );
    }
    return Stream.value(bytes);
  }

  @override
  void close() {
    closed = true;
  }
}
