import 'dart:convert';
import 'dart:typed_data';

import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/preferences_store.dart';

enum BackupKind { app, favorites }

class BackupInspection {
  BackupInspection._(
    this.kind,
    this.createdAt,
    this._records,
    this._preferences,
  );
  final BackupKind kind;
  final DateTime createdAt;
  final BackupRecords _records;
  final Map<String, Object?> _preferences;
  int get comics => _records.comics.length;
  int get lists => _records.lists.length;
  int get history => _records.history.length;
  int get readLater => _records.readLater.length;
  int get settings => _preferences.length;
}

/// Portable exports, complete validation, and database/prefs restore coordination.
/// No raw SQLite files, source configuration or private comic files escape here.
class BackupRepository {
  BackupRepository(this._store, this._preferences);
  final BackupStore _store;
  final PreferencesStore _preferences;
  bool _restoring = false;
  static const preferenceKeys = {
    'theme.settings',
    'home.settings',
    'comic_cards.settings',
    'favorites.open_action',
    'comments.keywords',
    'reader.settings',
    'search.settings',
    'search.preferences',
    'explore.order',
    'explore.disabled',
    'explore.filters',
    'category.source',
    'category.order',
    'category.disabled',
    'category.filters',
    'downloads.wifiOnly',
    'downloads.concurrency',
    'tagTranslation.enabled',
  };
  static const _listKeys = {
    'comments.keywords',
    'explore.order',
    'explore.disabled',
    'category.order',
    'category.disabled',
  };
  static const _boolKeys = {'downloads.wifiOnly', 'tagTranslation.enabled'};

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
  }) async {
    final records = await _store.snapshot(
      favoritesOnly: kind == BackupKind.favorites,
      comicKeys: comicKeys,
      listIds: listIds,
    );
    final preferences = kind == BackupKind.app
        ? await _preferences.getAll(allowList: preferenceKeys)
        : <String, Object?>{};
    return BackupArchive.encode({
      'type': kind == BackupKind.app
          ? 'oho-app-backup'
          : 'oho-favorites-backup',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'data': records.toJson(),
      'preferences': preferences,
    });
  }

  Future<BackupInspection> inspect(
    Stream<List<int>> stream, {
    BackupKind? expected,
  }) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > BackupArchive.maxBytes) {
        throw const FormatException('备份文件超过 32 MB');
      }
      bytes.add(chunk);
    }
    try {
      final data = BackupArchive.decode(bytes.takeBytes());
      final kind = switch (data['type']) {
        'oho-app-backup' => BackupKind.app,
        'oho-favorites-backup' => BackupKind.favorites,
        _ => throw const FormatException('不是受支持的 Oho 备份'),
      };
      if (expected != null && kind != expected) {
        throw const FormatException('请选择对应类型的备份文件');
      }
      final records = BackupRecords.decode(
        data['data'] as Map,
        favoritesOnly: kind == BackupKind.favorites,
      );
      final prefs = Map<String, Object?>.from(data['preferences'] as Map);
      if (kind == BackupKind.favorites && prefs.isNotEmpty) {
        throw const FormatException('收藏文件不能包含应用设置');
      }
      for (final entry in prefs.entries) {
        final key = entry.key;
        final value = entry.value;
        if (!preferenceKeys.contains(key)) {
          throw FormatException('备份包含不允许的设置：$key');
        }
        if (_listKeys.contains(key)) {
          if (value is! List ||
              value.length > 10000 ||
              value.any((v) => v is! String)) {
            throw FormatException('无效的列表设置：$key');
          }
        } else if (_boolKeys.contains(key)) {
          if (value is! bool) throw FormatException('无效的开关设置：$key');
        } else {
          if (value is! String) throw FormatException('无效的文本设置：$key');
          if (key == 'downloads.concurrency') {
            final count = int.tryParse(value);
            if (count == null || count < 1 || count > 6) {
              throw const FormatException('无效的下载并发设置');
            }
          } else if (key != 'category.source' && jsonDecode(value) is! Map) {
            throw FormatException('无效的 JSON 设置：$key');
          }
        }
      }
      return BackupInspection._(
        kind,
        DateTime.parse(data['createdAt'] as String),
        records,
        prefs,
      );
    } on FormatException {
      rethrow;
    } catch (error) {
      throw FormatException('备份内容无效：$error');
    }
  }

  Future<void> restore(BackupInspection backup, {required bool replace}) async {
    if (_restoring) throw StateError('已有恢复操作正在进行');
    _restoring = true;
    final settings = replace && backup.kind == BackupKind.app;
    Map<String, Object?>? previous;
    try {
      if (settings) {
        previous = await _preferences.getAll(allowList: preferenceKeys);
        await _preferences.replaceAllowed(backup._preferences, preferenceKeys);
      }
      await _store.restore(
        backup._records,
        favoritesOnly: backup.kind == BackupKind.favorites,
        replace: replace,
      );
    } catch (error) {
      if (previous != null) {
        try {
          await _preferences.replaceAllowed(previous, preferenceKeys);
        } catch (rollback) {
          throw StateError('恢复失败：$error；设置回滚失败：$rollback');
        }
      }
      rethrow;
    } finally {
      _restoring = false;
    }
  }
}
