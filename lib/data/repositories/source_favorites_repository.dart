import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

/// Source-owned favorite records stay distinct from the comics they reference.
class SourceFavoritesRepository {
  SourceFavoritesRepository._(
    this.sources,
    this._declaration,
    this._revision,
    this._cache,
  );
  final SourceRepository sources;
  final SourceInstance _declaration;
  final String _revision;
  final ComicCache? _cache;
  static Future<SourceFavoritesRepository> load(
    SourceRepository sources,
    String sourceId, {
    ComicCache? cache,
  }) async => SourceFavoritesRepository._(
    sources,
    await sources.load(sourceId),
    sources.registry.favoriteSources
            .where((entry) => entry.id == sourceId)
            .firstOrNull
            ?.revision ??
        '',
    cache,
  );
  Map get _options => _declaration.description['favorites'] as Map;
  String get sourceId => _declaration.manifest.id;

  ComicCursorCache? listCache(String folderId) => _cache?.cursorList(
    CursorListKey.favorites(
      sourceId: sourceId,
      revision: _revision,
      folderId: folderId,
    ),
  );

  void refreshListHeads() {
    _cache?.refreshCursorHeads(sourceId, kind: CursorListKind.favorites);
  }

  String get pagination => _declaration.pagination('getFavoriteComics');
  bool get hasFolders => _options['folders'] as bool;
  bool get singleMembership => _options['membership'] == 'single';
  String get stateMode =>
      _options['state'] as String? ??
      (_declaration.supports('getFavoriteStates') ? 'membership' : 'none');
  bool get canReadStates => stateMode != 'none';
  bool get canRemoveMemberships => singleMembership
      ? _declaration.supports('setFavorite')
      : _declaration.supports('removeFavorite');
  bool get canCreate => _options['create'] == true;
  static final _writes = <(String, String), Future<void>>{};

  /// Unsupported reads remain unknown. Failed supported reads propagate.
  Future<List<NetworkFavoriteState>> states(List<String> comicIds) async {
    if (comicIds.length > 200 ||
        comicIds.toSet().length != comicIds.length ||
        comicIds.any((id) => id.trim().isEmpty)) {
      throw const SourceException(
        'invalidData',
        'Expected unique favorite comic IDs',
      );
    }
    final byId = <String, NetworkFavoriteState>{};
    if (canReadStates) {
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
              byId.containsKey(id) ||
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

  /// Submit once using the editor's loaded state. No preflight or post-write read.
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
      refreshListHeads();
    } finally {
      if (identical(_writes[key], settled)) _writes.remove(key);
    }
  }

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
        final hook =
            capability == 'remove' &&
                _declaration.supports('removeFavoriteRecords')
            ? 'removeFavoriteRecords'
            : singleMembership && {'add', 'remove'}.contains(capability)
            ? 'setFavorite'
            : hooks[capability]!;
        if (!_declaration.supports(hook)) {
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
      if (comic.favoriteId.trim().isEmpty || !seen.add(comic.favoriteId)) {
        throw const SourceException('invalidData', '收藏页包含重复或无效的收藏记录，请刷新重试');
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
        if (!seen.add(comic.favoriteId)) {
          throw const SourceException('invalidData', '收藏记录在分页之间重复，请刷新重试');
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
  Future<void> delete(NetworkFavoriteFolder folder) async {
    await _folderCall(folder, 'delete', 'deleteFavoriteFolder');
    refreshListHeads();
  }

  Future<void> add(NetworkFavoriteFolder folder, List<String> ids) async {
    if (singleMembership) {
      for (final id in ids) {
        await set(id, folder: folder);
      }
    } else {
      await _folderCall(folder, 'add', 'addFavorite', {'comicIds': ids});
      refreshListHeads();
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
      refreshListHeads();
    }
  }

  /// List deletion uses record identity, never a guessed matching comic entry.
  Future<void> removeEntries(
    NetworkFavoriteFolder folder,
    List<NetworkFavoriteComic> entries,
  ) async {
    if (_declaration.supports('removeFavoriteRecords')) {
      await _folderCall(folder, 'remove', 'removeFavoriteRecords', {
        'favoriteIds': entries.map((entry) => entry.favoriteId).toList(),
      });
      refreshListHeads();
    } else {
      await remove(folder, entries.map((entry) => entry.summary.id).toList());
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
