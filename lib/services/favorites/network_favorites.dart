import '../../models/comics/comics.dart';
import '../../models/favorites/favorites.dart';
import '../source/catalog.dart';

class NetworkFavoriteFolder {
  NetworkFavoriteFolder(Map data)
    : id = data['id'] as String,
      name = data['name'] as String,
      count = data['count'] as int?,
      capabilities = Set<String>.from(data['capabilities'] as List? ?? []),
      sorts = {
        for (final value in data['sorts'] as List? ?? [])
          (value as Map)['value'] as String: value['label'] as String,
      };
  final String id;
  final String name;
  final int? count;
  final Set<String> capabilities;
  final Map<String, String> sorts;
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

/// Remote state is never overlaid with a local order or local memberships.
/// Every mutation is acknowledged by the website before callers refresh.
class NetworkFavorites {
  NetworkFavorites(this.plugin);
  final SourcePlugin plugin;
  String get sourceId => plugin.manifest.id;
  bool get canCreate =>
      (plugin.description['favorites'] as Map?)?['create'] == true;
  bool get canReorderFolders =>
      (plugin.description['favorites'] as Map?)?['reorderFolders'] == true;

  Future<List<NetworkFavoriteFolder>> folders() async {
    final values = await plugin.call('getFavoriteFolders') as List;
    final folders = values.map((v) => NetworkFavoriteFolder(v as Map)).toList();
    const hooks = {
      'rename': 'renameFavoriteFolder',
      'delete': 'deleteFavoriteFolder',
      'add': 'addFavorite',
      'remove': 'removeFavorite',
      'reorder': 'reorderFavoriteComics',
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

  Future<List<NetworkFavoriteComic>> comics(
    String folderId, {
    String? sort,
    bool Function()? cancelled,
  }) async {
    final result = <NetworkFavoriteComic>[];
    final seen = <String>{};
    var total = 1;
    for (var page = 1; page <= total; page++) {
      if (cancelled?.call() == true) {
        throw const SourceException('cancelled', '已取消');
      }
      final data = await plugin.call('getFavoriteComics', {
        'folderId': folderId,
        'page': page,
        'sort': ?sort,
      }) as Map;
      final pages = data['totalPages'] as int;
      if (page > 1 && pages != total) {
        throw const SourceException('invalidData', '网络收藏在读取期间发生变化，请重试');
      }
      total = pages;
      if (total > 10000) {
        throw const SourceException('limitExceeded', '收藏分页数量过大');
      }
      for (final value in data['items'] as List) {
        final comic = NetworkFavoriteComic(sourceId, value as Map);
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
  Future<void> reorderComics(NetworkFavoriteFolder folder, List<String> ids) =>
      _folderCall(folder, 'reorder', 'reorderFavoriteComics', {
        'comicIds': ids,
      });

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

  Future<void> reorderFolders(List<String> ids) async {
    if (!canReorderFolders) {
      throw const SourceException('unsupported', '网站不支持文件夹排序');
    }
    await plugin.call('reorderFavoriteFolders', {'folderIds': ids});
  }
}
