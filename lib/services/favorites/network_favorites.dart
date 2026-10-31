import '../../models/comics/comics.dart';
import '../../models/favorites/favorites.dart';
import '../source/catalog.dart';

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
    required this.totalPages,
  }) : items = List.unmodifiable(items);
  final List<NetworkFavoriteComic> items;
  final int totalPages;
}

/// Browsing reads one website page in its default order, without local filters.
/// Only explicit conversion to local favorites traverses all pages.
class NetworkFavorites {
  NetworkFavorites(this.plugin);
  final SourcePlugin plugin;
  String get sourceId => plugin.manifest.id;
  bool get hasFolders =>
      (plugin.description['favorites'] as Map)['folders'] as bool;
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
        if (!plugin.supports(hooks[capability]!)) {
          throw const SourceException('invalidData', '收藏文件夹声明了未实现的操作');
        }
      }
    }
    return folders;
  }

  Future<NetworkFavoritePage> page(String folderId, int page) async {
    if (page < 1) throw const SourceException('invalidData', '页码必须为正整数');
    final data = await plugin.call('getFavoriteComics', {
      'folderId': folderId,
      'page': page,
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
      totalPages: data['totalPages'] as int,
    );
  }

  Future<List<NetworkFavoriteComic>> allComics(
    String folderId, {
    bool Function()? cancelled,
  }) async {
    final result = <NetworkFavoriteComic>[];
    final seen = <String>{};
    var total = 1;
    for (var index = 1; index <= total; index++) {
      if (cancelled?.call() == true) {
        throw const SourceException('cancelled', '已取消');
      }
      final value = await page(folderId, index);
      if (index > 1 && value.totalPages != total) {
        throw const SourceException('invalidData', '网络收藏在读取期间发生变化，请重试');
      }
      total = value.totalPages;
      if (total > 10000) {
        throw const SourceException('limitExceeded', '收藏分页数量过大');
      }
      for (final comic in value.items) {
        if (!seen.add(comic.summary.id)) {
          throw const SourceException('invalidData', '收藏内容在分页之间重复，请刷新重试');
        }
        result.add(comic);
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
  Future<void> add(NetworkFavoriteFolder folder, List<String> ids) =>
      _folderCall(folder, 'add', 'addFavorite', {'comicIds': ids});
  Future<void> remove(NetworkFavoriteFolder folder, List<String> ids) =>
      _folderCall(folder, 'remove', 'removeFavorite', {'comicIds': ids});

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
