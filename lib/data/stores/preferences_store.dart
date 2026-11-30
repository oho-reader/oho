import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/settings.dart';

typedef PreferenceUnsubscribe = void Function();

/// Minimal local-substitutable adapter seam for persistent key-value storage.
abstract interface class PreferencesBackend {
  Future<Map<String, Object?>> getAll(Set<String> keys);

  /// A `null` value deletes [key]; otherwise [value] is `String`, `bool`, or
  /// `List<String>`.
  Future<void> set(String key, Object? value);
}

class _SharedPreferencesBackend implements PreferencesBackend {
  _SharedPreferencesBackend([SharedPreferencesAsync? storage])
    : _storage = storage ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _storage;

  @override
  Future<Map<String, Object?>> getAll(Set<String> keys) =>
      _storage.getAll(allowList: keys);

  @override
  Future<void> set(String key, Object? value) {
    if (value == null) return _storage.remove(key);
    if (value is String) return _storage.setString(key, value);
    if (value is bool) return _storage.setBool(key, value);
    if (value is List<String>) return _storage.setStringList(key, value);
    throw FormatException('不支持的设置类型：$key');
  }
}

enum PreferenceValueType { string, jsonMap, boolean, stringList }

/// Declarative descriptor for a single persisted preference key.
final class PreferenceKey<T extends Object> {
  const PreferenceKey._(
    this.name,
    this.type, {
    required this.backup,
    this.validate,
  });

  const PreferenceKey.string(
    String name, {
    bool backup = true,
    void Function(Object value)? validate,
  }) : this._(
         name,
         PreferenceValueType.string,
         backup: backup,
         validate: validate,
       );

  const PreferenceKey.jsonMap(
    String name, {
    bool backup = true,
    void Function(Object value)? validate,
  }) : this._(
         name,
         PreferenceValueType.jsonMap,
         backup: backup,
         validate: validate,
       );

  const PreferenceKey.bool(String name, {bool backup = true})
    : this._(name, PreferenceValueType.boolean, backup: backup);

  const PreferenceKey.stringList(String name, {bool backup = true})
    : this._(name, PreferenceValueType.stringList, backup: backup);

  static const maxListLength = 10000;

  final String name;
  final PreferenceValueType type;
  final bool backup;
  final void Function(Object value)? validate;

  Object validateRaw(Object? raw) {
    switch (type) {
      case PreferenceValueType.string:
        if (raw is! String) throw FormatException('无效的文本设置：$name');
        validate?.call(raw);
        return raw;
      case PreferenceValueType.jsonMap:
        if (raw is! String) throw FormatException('无效的文本设置：$name');
        final decoded = jsonDecode(raw);
        if (decoded is! Map) throw FormatException('无效的 JSON 设置：$name');
        validate?.call(raw);
        return raw;
      case PreferenceValueType.boolean:
        if (raw is! bool) throw FormatException('无效的开关设置：$name');
        return raw;
      case PreferenceValueType.stringList:
        if (raw is! List ||
            raw.length > maxListLength ||
            raw.any((v) => v is! String)) {
          throw FormatException('无效的列表设置：$name');
        }
        final list = raw.cast<String>().toList();
        validate?.call(list);
        return list;
    }
  }
}

void _validateFavoriteOpenAction(Object value) {
  if (value is! String ||
      !FavoriteOpenAction.values.any((action) => action.name == value)) {
    throw const FormatException('无效的收藏打开方式');
  }
}

void _validateConcurrency(Object value) {
  final count = value is String ? int.tryParse(value) : null;
  if (count == null || count < 1 || count > 6) {
    throw const FormatException('无效的下载并发设置');
  }
}

void _validateIsoDate(Object value) {
  if (value is! String) throw const FormatException('无效的自动检查日期');
  final date = DateTime.tryParse(value);
  if (date == null ||
      value.length != 10 ||
      date.toIso8601String().substring(0, 10) != value) {
    throw const FormatException('无效的自动检查日期');
  }
}

/// Single source of truth for preference keys, storage types, and backup schema.
abstract final class PrefKeys {
  static const themeSettings = PreferenceKey<String>.jsonMap('theme.settings');
  static const homeSettings = PreferenceKey<String>.jsonMap('home.settings');
  static const comicCardSettings = PreferenceKey<String>.jsonMap(
    'comic_cards.settings',
  );
  static const favoritesOpenAction = PreferenceKey<String>.string(
    'favorites.open_action',
    validate: _validateFavoriteOpenAction,
  );
  static const commentKeywords = PreferenceKey<List<String>>.stringList(
    'comments.keywords',
  );
  static const readerSettings = PreferenceKey<String>.jsonMap(
    'reader.settings',
  );
  static const searchSettings = PreferenceKey<String>.jsonMap(
    'search.settings',
  );
  static const searchPreferences = PreferenceKey<String>.jsonMap(
    'search.preferences',
  );
  static const exploreOrder = PreferenceKey<List<String>>.stringList(
    'explore.order',
  );
  static const exploreDisabled = PreferenceKey<List<String>>.stringList(
    'explore.disabled',
  );
  static const exploreFilters = PreferenceKey<String>.jsonMap(
    'explore.filters',
  );
  static const categorySource = PreferenceKey<String>.string('category.source');
  static const categoryOrder = PreferenceKey<List<String>>.stringList(
    'category.order',
  );
  static const categoryDisabled = PreferenceKey<List<String>>.stringList(
    'category.disabled',
  );
  static const categoryFilters = PreferenceKey<String>.jsonMap(
    'category.filters',
  );
  static const downloadsWifiOnly = PreferenceKey<bool>.bool(
    'downloads.wifiOnly',
  );
  static const downloadsConcurrency = PreferenceKey<String>.string(
    'downloads.concurrency',
    validate: _validateConcurrency,
  );
  static const tagTranslationEnabled = PreferenceKey<bool>.bool(
    'tagTranslation.enabled',
  );
  static const tagTranslationLastAttempt = PreferenceKey<String>.string(
    'tagTranslation.lastAttempt',
    backup: false,
  );
  static const tagTranslationLastWifiProbe = PreferenceKey<String>.string(
    'tagTranslation.lastWifiProbe',
    backup: false,
  );
  static const followingAutoCheck = PreferenceKey<bool>.bool(
    'following.autoCheck',
  );
  static const followingLastAutomaticDay = PreferenceKey<String>.string(
    'following.lastAutomaticDay',
    validate: _validateIsoDate,
  );
  static const imageFavoritesMasonry = PreferenceKey<bool>.bool(
    'image_favorites.masonry',
  );

  static const List<PreferenceKey<Object>> all = [
    themeSettings,
    homeSettings,
    comicCardSettings,
    favoritesOpenAction,
    commentKeywords,
    readerSettings,
    searchSettings,
    searchPreferences,
    exploreOrder,
    exploreDisabled,
    exploreFilters,
    categorySource,
    categoryOrder,
    categoryDisabled,
    categoryFilters,
    downloadsWifiOnly,
    downloadsConcurrency,
    tagTranslationEnabled,
    tagTranslationLastAttempt,
    tagTranslationLastWifiProbe,
    followingAutoCheck,
    followingLastAutomaticDay,
    imageFavoritesMasonry,
  ];

  static final Set<PreferenceKey<Object>> backup = Set.unmodifiable({
    for (final key in all)
      if (key.backup) key,
  });

  static final Set<String> backupNames = Set.unmodifiable({
    for (final key in backup) key.name,
  });

  static final Map<String, PreferenceKey<Object>> byName = Map.unmodifiable({
    for (final key in all) key.name: key,
  });

  static Map<String, Object?> validateBackup(Map<String, Object?> raw) {
    final validated = <String, Object?>{};
    for (final entry in raw.entries) {
      final descriptor = byName[entry.key];
      if (descriptor == null || !descriptor.backup) {
        throw FormatException('备份包含不允许的设置：${entry.key}');
      }
      validated[entry.key] = descriptor.validateRaw(entry.value);
    }
    return validated;
  }
}

abstract interface class PreferenceReader {
  Future<T?> get<T extends Object>(PreferenceKey<T> key);
  Future<Map<String, dynamic>?> getJsonMap(PreferenceKey<String> key);
}

abstract interface class PreferenceWriter {
  Future<void> set<T extends Object>(PreferenceKey<T> key, T value);
  Future<void> setJsonMap(PreferenceKey<String> key, Map<String, Object?> map);
  Future<void> removeKey(PreferenceKey<Object> key);
}

/// Scoped handle inside [PreferencesStore.runAtomic]; unusable after return.
abstract interface class PreferenceTx
    implements PreferenceReader, PreferenceWriter {}

class _PreferenceSubscriber {
  _PreferenceSubscriber(this.keys, this.onReload);
  final Set<String> keys;
  final Future<void> Function() onReload;
}

/// Non-relational settings with serialized writes, shared backup schema, and
/// reactive restore notifications. The caller owns the logger.
class PreferencesStore implements PreferenceReader, PreferenceWriter {
  PreferencesStore([SharedPreferencesAsync? storage])
    : this.withBackend(_SharedPreferencesBackend(storage));

  PreferencesStore.logged(AppLog log, [SharedPreferencesAsync? storage])
    : this.withBackend(_SharedPreferencesBackend(storage), log: log);

  PreferencesStore.withBackend(this._backend, {this._log});

  final PreferencesBackend _backend;
  final AppLog? _log;
  bool get hasLog => _log != null;
  final _known = <String, Object?>{};
  final _subscribers = <_PreferenceSubscriber>[];
  Future<void>? _tail;

  /// Enqueues work onto the non-poisoning FIFO queue. Errors propagate to the
  /// direct caller while the queue tail always settles cleanly.
  Future<T> _enqueue<T>(Future<T> Function() work) {
    final previous = _tail;
    final completer = Completer<T>();
    Future<void> run() async {
      if (previous != null) await previous;
      try {
        completer.complete(await work());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    }

    late final Future<void> current;
    current = run().whenComplete(() {
      if (identical(_tail, current)) _tail = null;
    });
    _tail = current;
    return completer.future;
  }

  /// Waits for all queued writes and transactions to settle. Never throws.
  Future<void> flush() => _tail ?? Future.value();

  Future<Map<String, Object?>> _readAllUnlocked(Set<String> keys) async {
    try {
      final values = await _backend.getAll(keys);
      _known.addAll(values);
      _log?.record(
        LogLevel.info,
        'preferences',
        'configuration',
        policy: LogPolicy.diagnostic,
        fields: {'values': values},
      );
      return values;
    } catch (error, stack) {
      _log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'keys': keys.toList()},
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<T?> _readSingleUnlocked<T>(String key) async {
    try {
      final values = await _backend.getAll({key});
      final raw = values[key];
      final value = raw is List<String> ? List<String>.of(raw) : raw;
      _known[key] = value;
      _log?.record(
        LogLevel.info,
        'preferences',
        'configuration',
        policy: LogPolicy.diagnostic,
        fields: {'key': key, 'value': value},
      );
      return value is T ? value : null;
    } catch (error, stack) {
      _log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'key': key},
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<void> _writeUnlocked(String key, Object? value) async {
    final normalized = value is List<String> ? List<String>.of(value) : value;
    Future<void> save() async {
      await _backend.set(key, normalized);
      _known[key] = normalized;
    }

    final logger = _log;
    if (logger == null) return save();
    await logger.run(
      'preferences',
      'save',
      save,
      policy: LogPolicy.diagnostic,
      fields: {
        'key': key,
        'before': _known.containsKey(key) ? _known[key] : {'unknown': true},
        'after': normalized,
      },
    );
  }

  // ---- Typed interface ----

  @override
  Future<T?> get<T extends Object>(PreferenceKey<T> key) =>
      _enqueue(() => _readSingleUnlocked<T>(key.name));

  @override
  Future<Map<String, dynamic>?> getJsonMap(PreferenceKey<String> key) async {
    final raw = await get(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> set<T extends Object>(PreferenceKey<T> key, T value) =>
      _enqueue(() => _writeUnlocked(key.name, value));

  @override
  Future<void> setJsonMap(
    PreferenceKey<String> key,
    Map<String, Object?> map,
  ) => set(key, jsonEncode(map));

  @override
  Future<void> removeKey(PreferenceKey<Object> key) =>
      _enqueue(() => _writeUnlocked(key.name, null));

  /// Runs an atomic read-modify-write block inside the serialized queue.
  Future<T> runAtomic<T>(Future<T> Function(PreferenceTx tx) action) =>
      _enqueue(() async {
        final tx = _ScopedPreferenceTx(this);
        try {
          return await action(tx);
        } finally {
          tx._active = false;
        }
      });

  /// Subscribes [onReload] to bulk restore updates touching any key in [keys].
  PreferenceUnsubscribe subscribe(
    Set<PreferenceKey<Object>> keys,
    Future<void> Function() onReload,
  ) {
    final sub = _PreferenceSubscriber({
      for (final key in keys) key.name,
    }, onReload);
    _subscribers.add(sub);
    return () => _subscribers.remove(sub);
  }

  // ---- Backup & restore interface ----

  Future<Map<String, Object?>> exportBackup() =>
      _enqueue(() => _readAllUnlocked(PrefKeys.backupNames));

  Map<String, Object?> validateBackup(Map<String, Object?> raw) =>
      PrefKeys.validateBackup(raw);

  /// Validates and replaces all backup-eligible keys inside the queue, then
  /// (when [notify] is true) releases the queue lock before awaiting matching
  /// reload subscribers independently and returning any refresh errors.
  Future<List<Object>> restoreBackup(
    Map<String, Object?> values, {
    bool notify = true,
  }) async {
    final validated = PrefKeys.validateBackup(values);
    await _enqueue(() async {
      for (final key in PrefKeys.backup) {
        await _writeUnlocked(key.name, validated[key.name]);
      }
    });
    if (!notify) return const [];
    return notifyReload(PrefKeys.backup);
  }

  /// Awaits all subscribers interested in [keys] outside the write queue so
  /// reload callbacks can freely read from this store without deadlocking.
  Future<List<Object>> notifyReload(Set<PreferenceKey<Object>> keys) async {
    final names = {for (final key in keys) key.name};
    final targets = [
      for (final sub in List<_PreferenceSubscriber>.of(_subscribers))
        if (sub.keys.any(names.contains)) sub,
    ];
    final errors = <Object>[];
    for (final sub in targets) {
      try {
        await sub.onReload();
      } catch (error, stack) {
        _log?.record(
          LogLevel.warning,
          'preferences',
          'reload_failed',
          fields: {'keys': sub.keys.toList()},
          error: error,
          stack: stack,
        );
        errors.add(error);
      }
    }
    return errors;
  }

  // ---- Raw string-key interface (for legacy callers and low-level tests) ----

  Future<Map<String, Object?>> getAll({Set<String>? allowList}) =>
      _enqueue(() => _readAllUnlocked(allowList ?? PrefKeys.backupNames));

  Future<String?> getString(String key) =>
      _enqueue(() => _readSingleUnlocked<String>(key));

  Future<List<String>?> getStringList(String key) =>
      _enqueue(() => _readSingleUnlocked<List<String>>(key));

  Future<bool?> getBool(String key) =>
      _enqueue(() => _readSingleUnlocked<bool>(key));

  Future<void> setString(String key, String value) =>
      _enqueue(() => _writeUnlocked(key, value));

  Future<void> setStringList(String key, List<String> value) =>
      _enqueue(() => _writeUnlocked(key, value));

  Future<void> setBool(String key, bool value) =>
      _enqueue(() => _writeUnlocked(key, value));

  Future<void> remove(String key) => _enqueue(() => _writeUnlocked(key, null));

  Future<void> replaceAllowed(Map<String, Object?> values, Set<String> keys) =>
      _enqueue(() async {
        for (final key in keys) {
          final value = values[key];
          if (value == null) {
            await _writeUnlocked(key, null);
          } else if (value is String || value is bool) {
            await _writeUnlocked(key, value);
          } else if (value is List) {
            await _writeUnlocked(key, value.cast<String>().toList());
          } else {
            throw FormatException('不支持的设置类型：$key');
          }
        }
      });
}

class _ScopedPreferenceTx implements PreferenceTx {
  _ScopedPreferenceTx(this._store);
  final PreferencesStore _store;
  bool _active = true;

  void _checkActive() {
    if (!_active) {
      throw StateError('PreferenceTx cannot be used after runAtomic completes');
    }
  }

  @override
  Future<T?> get<T extends Object>(PreferenceKey<T> key) {
    _checkActive();
    return _store._readSingleUnlocked<T>(key.name);
  }

  @override
  Future<Map<String, dynamic>?> getJsonMap(PreferenceKey<String> key) async {
    final raw = await get(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> set<T extends Object>(PreferenceKey<T> key, T value) {
    _checkActive();
    return _store._writeUnlocked(key.name, value);
  }

  @override
  Future<void> setJsonMap(
    PreferenceKey<String> key,
    Map<String, Object?> map,
  ) => set(key, jsonEncode(map));

  @override
  Future<void> removeKey(PreferenceKey<Object> key) {
    _checkActive();
    return _store._writeUnlocked(key.name, null);
  }
}
