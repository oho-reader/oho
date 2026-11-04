import '../../models/comics/comics.dart';
import '../../models/comics/pagination.dart';
import '../../models/favorites/favorites.dart';
import '../source/catalog.dart';

/// null is unknown, independently for membership and folder assignment.
class NetworkFavoriteState {
  const NetworkFavoriteState(this.comicId, this.isFavorited, this.folderIds);
  final String comicId;
  final bool? isFavorited;
  final List<String>? folderIds;
}

class NetworkFavoriteFolder {
  NetworkFavoriteFolder(Map data)
    : id = data['id'] as String,
      name = data['name'] as String,
      count = data['count'] as int?,
      capabilities = Set<String>.from(data['capabilities'] as List? ?? []);
  final String id;
  final String name;
  final int? count;
  final Set<String> capabilities;
}

class NetworkFavoriteComic {
  NetworkFavoriteComic(String source, Map data)
    : summary = ComicSummary.fromJson(source, data),
      addedAt = data['addedAt'] == null
          ? null
          : DateTime.parse(data['addedAt'] as String);
  final ComicSummary summary;
  final DateTime? addedAt;
  FavoriteItem get item =>
      FavoriteItem(summary.identity, summary.title, summary: summary);
}

class NetworkFavoritePage {
  NetworkFavoritePage({
    required Iterable<NetworkFavoriteComic> items,
    this.totalPages,
    this.nextCursor,
    this.prevCursor,
    this.position,
    this.seek,
    this.pagination = 'page',
  }) : items = List.unmodifiable(items);
  final List<NetworkFavoriteComic> items;
  final int? totalPages;
  final String? nextCursor;
  final String? prevCursor;
  final String? position;
  final ComicSeekCapabilities? seek;
  final String pagination;

  ComicPage get comicPage => _FavoriteComicPage(this);
  static List<NetworkFavoriteComic> itemsFor(ComicPage? page) =>
      page is _FavoriteComicPage ? page.favorites.items : const [];
}

class _FavoriteComicPage extends ComicPage {
  _FavoriteComicPage(this.favorites)
    : super(
        items: favorites.items.map((item) => item.summary),
        totalPages: favorites.totalPages,
        pagination: favorites.pagination,
        nextCursor: favorites.nextCursor,
        prevCursor: favorites.prevCursor,
        position: favorites.position,
        seek: favorites.seek,
      );
  final NetworkFavoritePage favorites;
}

/// Browsing preserves source-provided server order, without local sorting/filters.
/// Only explicit conversion to local favorites traverses all pages.
class NetworkFavorites {
  NetworkFavorites(this.plugin);
  final SourcePlugin plugin;
  String get sourceId => plugin.manifest.id;
  String get pagination => plugin.pagination('getFavoriteComics');
  bool get hasFolders =>
      (plugin.description['favorites'] as Map)['folders'] as bool;
  bool get singleMembership =>
      (plugin.description['favorites'] as Map?)?['membership'] == 'single';
  bool get canReadStates => plugin.supports('getFavoriteStates');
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
        final values =
            await plugin.call('getFavoriteStates', {'comicIds': batch}) as List;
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
    if (!singleMembership || !plugin.supports('setFavorite')) {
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
      await plugin.call('setFavorite', {
        'comicId': comicId,
        'folderId': folder?.id,
      });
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
      (plugin.description['favorites'] as Map?)?['create'] == true;

  Future<List<NetworkFavoriteFolder>> folders() async {
    final values = await plugin.call('getFavoriteFolders') as List;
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
        if (!plugin.supports(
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
    final data = await plugin.call('getFavoriteComics', {
      'folderId': folderId,
      ...plugin.pageArguments(
        'getFavoriteComics',
        page,
        cursor: cursor,
        seek: seek?.toJson(),
      ),
    }) as Map;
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
    await plugin.call(method, {'folderId': folder.id, ...args});
  }

  Future<void> create(String name) async {
    if (!canCreate) throw const SourceException('unsupported', '网站不支持创建收藏文件夹');
    await plugin.call('createFavoriteFolder', {'name': name.trim()});
  }
}
