import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

/// Browsing preserves source-provided server order, without local sorting/filters.
/// Only explicit conversion to local favorites traverses all pages.
class SourceFavoritesRepository {
  SourceFavoritesRepository._(this.sources, this._declaration);
  final SourceRepository sources;
  final SourceInstance _declaration;
  static Future<SourceFavoritesRepository> load(
    SourceRepository sources,
    String sourceId,
  ) async => SourceFavoritesRepository._(sources, await sources.load(sourceId));
  String get sourceId => _declaration.manifest.id;
  String get pagination => _declaration.pagination('getFavoriteComics');
  bool get hasFolders =>
      (_declaration.description['favorites'] as Map)['folders'] as bool;
  bool get singleMembership =>
      (_declaration.description['favorites'] as Map?)?['membership'] ==
      'single';
  bool get canReadStates => _declaration.supports('getFavoriteStates');
  static final _writes = <(String, String), Future<void>>{};

  /// Missing entries remain unknown; never scan folder pages to infer membership.
  Future<List<NetworkFavoriteState>> states(List<String> comicIds) async {
    if (comicIds.length > 200 ||
        comicIds.toSet().length != comicIds.length ||
        comicIds.any((id) => id.trim().isEmpty)) {
      throw const SourceException(
        'invalidData',
        'Expected at most 200 unique comic IDs',
      );
    }
    if (comicIds.isEmpty) return [];
    final byId = <String, NetworkFavoriteState>{};
    if (canReadStates) {
      // A 200-album lookup cannot fit one 30s hook when each HTTP request may
      // take 25s. Keep each invocation to one bounded four-request wave.
      for (var start = 0; start < comicIds.length; start += 4) {
        final batch = comicIds.skip(start).take(4).toList();
        final values = await (await sources.load(
          sourceId,
        )).call('getFavoriteStates', {'comicIds': batch}) as List;
        for (final value in values) {
          final data = value as Map;
          final id = data['comicId'] as String;
          final folders = data['folderIds'] == null
              ? null
              : List<String>.from(data['folderIds'] as List);
          if (!batch.contains(id) ||
              (singleMembership && folders != null && folders.length > 1)) {
            throw const SourceException(
              'invalidData',
              'Invalid requested favorite state',
            );
          }
          byId[id] = NetworkFavoriteState(
            id,
            data['isFavorited'] as bool?,
            folders,
          );
        }
      }
    }
    return [
      for (final id in comicIds)
        byId[id] ?? NetworkFavoriteState(id, null, null),
    ];
  }

  /// Desired state, not a toggle. The source MUST re-read before writing and
  /// reconcile uncertain toggles itself. No host retries or inferred folder 0.
  Future<void> set(String comicId, {NetworkFavoriteFolder? folder}) async {
    if (!singleMembership || !_declaration.supports('setFavorite')) {
      throw const SourceException(
        'unsupported',
        'Single membership writes unsupported',
      );
    }
    if (comicId.trim().isEmpty ||
        (folder != null && !folder.capabilities.contains('add'))) {
      throw const SourceException('invalidData', 'Invalid favorite target');
    }
    final key = (sourceId, comicId);
    final result = (_writes[key] ?? Future<void>.value()).then((_) async {
      await (await sources.load(sourceId))
          .call('setFavorite', {'comicId': comicId, 'folderId': folder?.id});
    });
    final settled = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _writes[key] = settled;
    try {
      await result;
    } finally {
      if (identical(_writes[key], settled)) _writes.remove(key);
    }
  }

  bool get canCreate =>
      (_declaration.description['favorites'] as Map?)?['create'] == true;

  Future<List<NetworkFavoriteFolder>> folders() async {
    final values =
        await (await sources.load(sourceId)).call('getFavoriteFolders') as List;
    final folders = values.map((v) => NetworkFavoriteFolder(v as Map)).toList();
    if (!hasFolders &&
        (folders.length != 1 ||
            folders.single.capabilities.any(
              (value) => value == 'rename' || value == 'delete',
            ))) {
      throw const SourceException(
        'invalidData',
        '无文件夹的网络收藏必须返回一个不支持重命名或删除的收藏容器',
      );
    }
    const hooks = {
      'rename': 'renameFavoriteFolder',
      'delete': 'deleteFavoriteFolder',
      'add': 'addFavorite',
      'remove': 'removeFavorite',
    };
    for (final folder in folders) {
      for (final capability in folder.capabilities) {
        if (!_declaration.supports(
          singleMembership && {'add', 'remove'}.contains(capability)
              ? 'setFavorite'
              : hooks[capability]!,
        )) {
          throw const SourceException('invalidData', '收藏文件夹声明了未实现的操作');
        }
      }
    }
    return folders;
  }

  Future<NetworkFavoritePage> page(
    String folderId,
    int page, {
    String? cursor,
    ComicSeekRequest? seek,
  }) async {
    if (page < 1) throw const SourceException('invalidData', '页码必须为正整数');
    final data = await (await sources.load(sourceId)).call(
      'getFavoriteComics',
      {
        'folderId': folderId,
        ..._declaration.pageArguments(
          'getFavoriteComics',
          page,
          cursor: cursor,
          seek: seek?.toJson(),
        ),
      },
    ) as Map;
    final seen = <String>{};
    final items = <NetworkFavoriteComic>[];
    for (final value in data['items'] as List) {
      final comic = NetworkFavoriteComic(sourceId, value as Map);
      if (!seen.add(comic.summary.id)) {
        throw const SourceException('invalidData', '收藏页包含重复漫画，请刷新重试');
      }
      items.add(comic);
    }
    return NetworkFavoritePage(
      items: items,
      totalPages: pagination == 'page' ? data['totalPages'] as int : null,
      nextCursor: pagination == 'cursor' ? data['nextCursor'] as String? : null,
      prevCursor: pagination == 'cursor' ? data['prevCursor'] as String? : null,
      position: pagination == 'cursor' ? data['position'] as String? : null,
      seek: pagination == 'cursor' && data['seek'] != null
          ? ComicSeekCapabilities.fromJson(data['seek'] as Map)
          : null,
      pagination: pagination,
    );
  }

  Future<List<NetworkFavoriteComic>> allComics(
    String folderId, {
    bool Function()? cancelled,
  }) async {
    final result = <NetworkFavoriteComic>[];
    final seen = <String>{};
    var total = 1;
    String? cursor;
    final cursors = <String>{};
    for (var index = 1; pagination == 'cursor' || index <= total; index++) {
      if (index > 10000) {
        throw const SourceException('limitExceeded', '收藏分页数量过大');
      }
      if (cancelled?.call() == true) {
        throw const SourceException('cancelled', '已取消');
      }
      final value = await page(folderId, index, cursor: cursor);
      if (pagination == 'page' && index > 1 && value.totalPages != total) {
        throw const SourceException('invalidData', '网络收藏在读取期间发生变化，请重试');
      }
      total = value.totalPages ?? 1;
      if (total > 10000) {
        throw const SourceException('limitExceeded', '收藏分页数量过大');
      }
      for (final comic in value.items) {
        if (!seen.add(comic.summary.id)) {
          throw const SourceException('invalidData', '收藏内容在分页之间重复，请刷新重试');
        }
        result.add(comic);
      }
      if (pagination == 'cursor') {
        cursor = value.nextCursor;
        if (cursor == null) break;
        if (!cursors.add(cursor)) {
          throw const SourceException('invalidData', '收藏游标重复');
        }
      }
    }
    if (cancelled?.call() == true) {
      throw const SourceException('cancelled', '已取消');
    }
    return result;
  }

  Future<void> rename(NetworkFavoriteFolder folder, String name) => _folderCall(
    folder,
    'rename',
    'renameFavoriteFolder',
    {'name': name.trim()},
  );
  Future<void> delete(NetworkFavoriteFolder folder) =>
      _folderCall(folder, 'delete', 'deleteFavoriteFolder');
  Future<void> add(NetworkFavoriteFolder folder, List<String> ids) async {
    if (singleMembership) {
      for (final id in ids) {
        await set(id, folder: folder);
      }
    } else {
      await _folderCall(folder, 'add', 'addFavorite', {'comicIds': ids});
    }
  }

  Future<void> remove(NetworkFavoriteFolder folder, List<String> ids) async {
    if (singleMembership) {
      if (!folder.capabilities.contains('remove')) {
        throw const SourceException('unsupported', 'Removal unsupported');
      }
      for (final id in ids) {
        await set(id);
      }
    } else {
      await _folderCall(folder, 'remove', 'removeFavorite', {'comicIds': ids});
    }
  }

  Future<void> _folderCall(
    NetworkFavoriteFolder folder,
    String capability,
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    if (!folder.capabilities.contains(capability)) {
      throw const SourceException('unsupported', '网站不支持此操作');
    }
    await (await sources.load(sourceId))
        .call(method, {'folderId': folder.id, ...args});
  }

  Future<void> create(String name) async {
    if (!canCreate) throw const SourceException('unsupported', '网站不支持创建收藏文件夹');
    await (await sources.load(sourceId))
        .call('createFavoriteFolder', {'name': name.trim()});
  }
}

/// Receipts are scoped to (desired folder, comic), not inferred memberships.
/// Unknown outcomes cannot be resubmitted in this session until reads prove success.
class FavoriteWriteSession extends ChangeNotifier {
  FavoriteWriteSession(this.service, this.items, {required this.canRemove});
  final SourceFavoritesRepository service;
  final List<FavoriteItem> items;
  bool canRemove;
  final states = <String, NetworkFavoriteState>{};
  final results = <(String?, String), FavoriteWriteResult>{};
  bool loading = false;
  bool writing = false;
  String? error;
  int writeVersion = 0;
  bool _disposed = false;
  bool get busy => loading || writing;
  void _publish() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    if (busy || _disposed) return;
    loading = true;
    _publish();
    await _read();
    loading = false;
    _publish();
  }

  Future<void> _read() async {
    states.clear();
    error = null;
    final ids = items.map((item) => item.identity.id).toSet().toList();
    for (var start = 0; start < ids.length; start += 200) {
      try {
        final values = await service.states(
          ids.sublist(start, math.min(start + 200, ids.length)),
        );
        if (_disposed) return;
        for (final value in values) {
          states[value.comicId] = value;
        }
      } catch (failure) {
        if (_disposed) return;
        error = '无法读取网络收藏状态：$failure';
      }
    }
    for (final entry in results.entries.toList()) {
      final (folder, id) = entry.key;
      final state = states[id];
      if (entry.value.status == FavoriteWriteStatus.success) {
        if ((folder == null && state?.isFavorited == true) ||
            (folder != null && state?.isFavorited == false) ||
            (folder != null &&
                state?.folderIds != null &&
                !state!.folderIds!.contains(folder))) {
          results.remove(entry.key);
        }
        continue;
      }
      if (entry.value.status != FavoriteWriteStatus.unknown) continue;
      final confirmed = folder == null
          ? state?.isFavorited == false
          : state?.isFavorited == true &&
                state?.folderIds?.contains(folder) == true;
      if (confirmed) {
        _acknowledge(entry.key, '已核对：操作已完成');
        writeVersion++;
      }
    }
  }

  bool canWrite(String? folderId) =>
      !busy &&
      (folderId != null || canRemove) &&
      items.any((item) {
        final id = item.identity.id;
        final status = states[id]?.isFavorited;
        final receipt = results[(folderId, id)]?.status;
        return status != null &&
            (folderId != null || status) &&
            receipt != FavoriteWriteStatus.success &&
            receipt != FavoriteWriteStatus.unknown;
      });

  Future<void> submit({NetworkFavoriteFolder? folder}) async {
    if (!canWrite(folder?.id) || _disposed) return;
    writing = true;
    error = null;
    _publish();
    var attempted = false;
    try {
      for (final item in items) {
        if (_disposed) return;
        final id = item.identity.id;
        final key = (folder?.id, id);
        final previous = results[key]?.status;
        if (previous == FavoriteWriteStatus.success ||
            previous == FavoriteWriteStatus.unknown) {
          continue;
        }
        final status = states[id]?.isFavorited;
        if (status == null) {
          results[key] = const FavoriteWriteResult(
            FavoriteWriteStatus.failed,
            '状态未知，未写入，请重试读取状态',
          );
          continue;
        }
        if (folder == null && !status) {
          _acknowledge(key, '未收藏，无需取消');
          continue;
        }
        attempted = true;
        try {
          await service.set(id, folder: folder);
          _acknowledge(
            key,
            folder == null ? '已确认取消网络收藏' : '已确认保存到“${folder.name}”',
          );
        } catch (failure) {
          final uncertain =
              failure is! SourceException ||
              {
                'outcomeUnknown',
                'timeout',
                'networkError',
                'runtimeClosed',
                'cancelled',
              }.contains(failure.code);
          results[key] = FavoriteWriteResult(
            uncertain
                ? FavoriteWriteStatus.unknown
                : FavoriteWriteStatus.failed,
            uncertain ? '结果未知，需核对；不会自动重试：$failure' : '操作失败：$failure',
          );
        }
        _publish();
      }
      await _read();
    } finally {
      if (attempted) writeVersion++;
      writing = false;
      _publish();
    }
  }

  void _acknowledge((String?, String) key, String message) {
    results.removeWhere(
      (other, result) =>
          other.$2 == key.$2 &&
          other != key &&
          result.status == FavoriteWriteStatus.success,
    );
    results[key] = FavoriteWriteResult(FavoriteWriteStatus.success, message);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
