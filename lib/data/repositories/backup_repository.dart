import 'dart:convert';
import 'dart:typed_data';

import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/backup_encryption.dart';
import 'package:oho/data/models/source_backup.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/preferences_store.dart';

enum BackupKind { app, favorites }

class BackupCancelled implements Exception {
  const BackupCancelled();
}

class BackupInspection {
  BackupInspection._(
    this.kind,
    this.createdAt,
    this._records,
    this._preferences,
    this._sources,
  );
  final List<SourceBackup> _sources;
  int get sources => _sources.length;
  int get images => _records.images.length;
  final BackupKind kind;
  final DateTime createdAt;
  final BackupRecords _records;
  final Map<String, Object?> _preferences;
  int get comics => _records.comics.length;
  int get lists => _records.lists.length;
  int get history => _records.history.length;
  int get readLater => _records.readLater.length;
  int get following => _records.following.length;
  int get settings => _preferences.length;
}

/// Portable exports, complete validation, and database/prefs restore coordination.
/// Source credentials only leave the app inside a password-encrypted container.
class BackupRepository {
  BackupRepository(this._store, this._preferences, {this.sources, this.log});
  final AppLog? log;
  final SourceRepository? sources;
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
    'following.autoCheck',
    'following.lastAutomaticDay',
  };
  static const _listKeys = {
    'comments.keywords',
    'explore.order',
    'explore.disabled',
    'category.order',
    'category.disabled',
  };
  static const _boolKeys = {
    'downloads.wifiOnly',
    'tagTranslation.enabled',
    'following.autoCheck',
  };

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
    String? password,
  }) =>
      log?.run(
        'backup',
        'export',
        () => _export(
          kind,
          comicKeys: comicKeys,
          listIds: listIds,
          password: password,
        ),
        fields: {
          'kind': kind.name,
          'comicKeys': comicKeys?.toList(),
          'listIds': listIds?.toList(),
        },
        resultFields: (bytes) => {'bytes': bytes.length},
      ) ??
      _export(kind, comicKeys: comicKeys, listIds: listIds, password: password);

  Future<Uint8List> _export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
    String? password,
  }) async {
    if (kind == BackupKind.app && password == null) {
      throw const FormatException('应用备份需要设置密码');
    }
    final records = await _store.snapshot(
      favoritesOnly: kind == BackupKind.favorites,
      comicKeys: comicKeys,
      listIds: listIds,
    );
    final preferences = kind == BackupKind.app
        ? await _preferences.getAll(allowList: preferenceKeys)
        : <String, Object?>{};
    final sourceBackups = kind == BackupKind.app
        ? await sources?.exportBackups() ?? <SourceBackup>[]
        : <SourceBackup>[];
    final archive = BackupArchive.encode({
      'type': kind == BackupKind.app
          ? 'oho-app-backup'
          : 'oho-favorites-backup',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'data': records.toJson(),
      'preferences': preferences,
      if (kind == BackupKind.app)
        'sources': sourceBackups.map((s) => s.toJson()).toList(),
    });
    final result = kind == BackupKind.app
        ? await BackupEncryption.encrypt(archive, password!)
        : archive;
    if (result.length > BackupArchive.maxBytes) {
      throw const FormatException('备份超过 32 MB');
    }
    return result;
  }

  Future<BackupInspection> inspect(
    Stream<List<int>> stream, {
    BackupKind? expected,
    Future<String?> Function()? requestPassword,
    String? password,
  }) =>
      log?.run(
        'backup',
        'inspect',
        () => _inspect(
          stream,
          expected: expected,
          requestPassword: requestPassword,
          password: password,
        ),
        fields: {'kind': expected?.name},
        isCancellation: (error) => error is BackupCancelled,
        resultFields: (backup) => {
          'kind': backup.kind.name,
          'comics': backup.comics,
          'sources': backup.sources,
        },
      ) ??
      _inspect(
        stream,
        expected: expected,
        requestPassword: requestPassword,
        password: password,
      );

  Future<BackupInspection> _inspect(
    Stream<List<int>> stream, {
    BackupKind? expected,
    Future<String?> Function()? requestPassword,
    String? password,
  }) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > BackupArchive.maxBytes) {
        throw const FormatException('备份文件超过 32 MB');
      }
      bytes.add(chunk);
    }
    try {
      var content = bytes.takeBytes();
      final encrypted = BackupEncryption.isEncrypted(content);
      if (encrypted) {
        final secret = password ?? await requestPassword?.call();
        if (secret == null) throw const BackupCancelled();
        content = await BackupEncryption.decrypt(content, secret);
      }
      final data = BackupArchive.decode(content);
      final rawSources = data['sources'] ?? const [];
      if (rawSources is! List ||
          rawSources.length > 1000 ||
          (!encrypted && rawSources.isNotEmpty)) {
        throw const FormatException('漫画源和登录信息必须使用加密备份');
      }
      final sources = rawSources
          .map((v) => SourceBackup.fromJson(v as Map))
          .toList();
      if (sources.map((s) => s.id).toSet().length != sources.length) {
        throw const FormatException('备份包含重复漫画源');
      }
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
      if (kind == BackupKind.favorites &&
          (prefs.isNotEmpty || sources.isNotEmpty)) {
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
          } else if (key == 'following.lastAutomaticDay') {
            final date = DateTime.tryParse(value);
            if (date == null ||
                value.length != 10 ||
                date.toIso8601String().substring(0, 10) != value) {
              throw const FormatException('无效的自动检查日期');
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
        sources,
      );
    } on BackupCancelled {
      rethrow;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('备份内容无效');
    }
  }

  Future<void> restore(BackupInspection backup, {required bool replace}) =>
      log?.run(
        'backup',
        'restore',
        () => _restore(backup, replace: replace),
        fields: {
          'kind': backup.kind.name,
          'replace': replace,
          'createdAt': backup.createdAt.toIso8601String(),
          'comics': backup.comics,
          'sources': backup.sources,
          'settings': backup.settings,
        },
      ) ??
      _restore(backup, replace: replace);

  Future<void> _restore(
    BackupInspection backup, {
    required bool replace,
  }) async {
    if (_restoring) throw StateError('已有恢复操作正在进行');
    _restoring = true;
    final settings = replace && backup.kind == BackupKind.app;
    Map<String, Object?>? previous;
    List<SourceBackup>? previousSources;
    try {
      if (backup._sources.isNotEmpty) {
        final repository = sources;
        if (repository == null) throw StateError('漫画源存储不可用');
        previousSources = await repository.exportBackups();
        await repository.restoreBackups(backup._sources, replace: replace);
      }
      if (settings) {
        previous = await _preferences.getAll(allowList: preferenceKeys);
        await _preferences.replaceAllowed(backup._preferences, preferenceKeys);
      }
      await _store.restore(
        backup._records,
        favoritesOnly: backup.kind == BackupKind.favorites,
        replace: replace,
      );
    } catch (error, stack) {
      log?.record(
        LogLevel.error,
        'backup',
        'restore_step_failed',
        error: error,
        stack: stack,
      );
      var rollbackFailed = false;
      if (previousSources != null) {
        try {
          final ids = previousSources.map((s) => s.id).toSet();
          for (final source in sources!.installed.toList()) {
            if (!ids.contains(source.manifest.id)) {
              await sources!.remove(source.manifest.id);
            }
          }
          await sources!.restoreBackups(previousSources, replace: true);
        } catch (error, stack) {
          log?.record(
            LogLevel.error,
            'backup',
            'rollback_failed',
            fields: {'phase': 'sources'},
            error: error,
            stack: stack,
          );
          rollbackFailed = true;
        }
      }
      if (previous != null) {
        try {
          await _preferences.replaceAllowed(previous, preferenceKeys);
        } catch (error, stack) {
          log?.record(
            LogLevel.error,
            'backup',
            'rollback_failed',
            fields: {'phase': 'preferences'},
            error: error,
            stack: stack,
          );
          rollbackFailed = true;
        }
      }
      if (rollbackFailed) {
        throw StateError('恢复失败，部分数据未能完整回滚');
      }
      rethrow;
    } finally {
      _restoring = false;
    }
  }
}
