import 'dart:convert';

/// The only values crossing the plugin boundary are JSON and Uint8List.
typedef SourceHostCall = Future<Object?> Function(
  String method,
  Map<String, Object?> args,
);

class SourceException implements Exception {
  const SourceException(this.code, this.message, {this.stack});
  final String code;
  final String message;
  final String? stack;

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    if (stack != null) 'stack': stack,
  };
  factory SourceException.fromJson(Map<String, Object?> value) =>
      SourceException(
        value['code'] as String? ?? 'scriptError',
        value['message'] as String? ?? 'Plugin failed',
        stack: value['stack'] as String?,
      );
  @override
  String toString() => '$code: $message';
}

Map<String, Object?> sourceObject(Object? value, String label) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw SourceException('invalidData', '$label must be an object');
  }
  return Map<String, Object?>.from(value);
}

String sourceString(Object? value, String label) {
  if (value is! String || value.trim().isEmpty) {
    throw SourceException('invalidData', '$label must be a non-empty string');
  }
  return value;
}

class SourceManifest {
  SourceManifest._(this.json);
  static const apiVersion = 1;
  static const maxScriptBytes = 2 * 1024 * 1024;
  final Map<String, Object?> json;
  String get id => json['id']! as String;
  String get name => json['name']! as String;
  String get version => json['version']! as String;

  /// A JSON header is parsed without executing any JavaScript.
  factory SourceManifest.parse(String script) {
    if (utf8.encode(script).length > maxScriptBytes ||
        script.contains('\u0000')) {
      throw const SourceException(
        'invalidManifest',
        'Invalid or oversized script',
      );
    }
    final match = RegExp(r'^\s*/\*\s*@oho-source\s*\n([\s\S]*?)\*/')
        .firstMatch(script);
    if (match == null) {
      throw const SourceException(
        'invalidManifest',
        'Missing @oho-source JSON header',
      );
    }
    try {
      final json = sourceObject(jsonDecode(match[1]!), 'manifest');
      final id = sourceString(json['id'], 'id');
      if (id == 'local' ||
          id.length > 128 ||
          !RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$').hasMatch(id)) {
        throw const SourceException(
          'invalidManifest',
          'Invalid or reserved source id',
        );
      }
      sourceString(json['name'], 'name');
      sourceString(json['version'], 'version');
      if (json['apiVersion'] is! int || json['apiVersion'] != apiVersion) {
        throw const SourceException(
          'incompatibleApi',
          'Only apiVersion 1 is supported',
        );
      }
      return SourceManifest._(Map.unmodifiable(json));
    } on SourceException {
      rethrow;
    } catch (error) {
      throw SourceException('invalidManifest', '$error');
    }
  }
}

/// Engine-specific handles never escape this seam.
abstract interface class SourceRuntime {
  Map<String, Object?> get description;
  Future<Object?> invoke(String method, Map<String, Object?> args);
  Future<void> close();
}

typedef SourceRuntimeFactory = Future<SourceRuntime> Function(
  String script,
  SourceHostCall host,
);

const sourceMethods = {
  'getComic',
  'getChapters',
  'getChapter',
  'resolveImage',
  'resolveCover',
  'transformImage',
  'search',
  'getList',
  'getCategories',
  'getFavoriteFolders',
  'getFavoriteComics',
  'createFavoriteFolder',
  'renameFavoriteFolder',
  'deleteFavoriteFolder',
  'addFavorite',
  'removeFavorite',
  'reorderFavoriteFolders',
  'reorderFavoriteComics',
  'getSettings',
  'onAction',
  'onSettingChanged',
};

/// Validate plugin results before any presentation or persistence consumes them.
void validateSourceResult(String method, Object? result) {
  void comic(Object? value) {
    final item = sourceObject(value, 'comic');
    sourceString(item['id'], 'comic.id');
    sourceString(item['title'], 'comic.title');
    if (item['coverUrl'] != null) _url(item['coverUrl']);
    for (final key in ['description', 'status']) {
      if (item[key] != null && item[key] is! String) {
        throw SourceException(
          'invalidData',
          'comic.$key must be a string or null',
        );
      }
    }
    if (item['tags'] != null) {
      for (final tag in _list(item['tags'], 'tags')) {
        final data = sourceObject(tag, 'tag');
        sourceString(data['kind'], 'tag.kind');
        sourceString(data['name'], 'tag.name');
        if (data.containsKey('group')) sourceString(data['group'], 'tag.group');
        if (data['target'] != null) sourceObject(data['target'], 'tag.target');
      }
    }
  }

  switch (method) {
    case 'getFavoriteFolders':
      final ids = <String>{};
      for (final value in _list(result, 'favorite folders')) {
        final folder = sourceObject(value, 'favorite folder');
        final id = sourceString(folder['id'], 'folder.id');
        if (!ids.add(id)) {
          throw const SourceException('invalidData', 'Duplicate folder id');
        }
        sourceString(folder['name'], 'folder.name');
        if (folder['count'] != null &&
            (folder['count'] is! int || (folder['count'] as int) < 0)) {
          throw const SourceException('invalidData', 'Invalid folder count');
        }
        for (final capability in _list(
          folder['capabilities'] ?? [],
          'capabilities',
        )) {
          if (!{
            'rename',
            'delete',
            'add',
            'remove',
            'reorder',
          }.contains(capability)) {
            throw const SourceException(
              'invalidData',
              'Invalid folder capability',
            );
          }
        }
        final sorts = <String>{};
        for (final value in _list(folder['sorts'] ?? [], 'sorts')) {
          final sort = sourceObject(value, 'sort');
          if (!sorts.add(sourceString(sort['value'], 'sort.value'))) {
            throw const SourceException('invalidData', 'Duplicate sort');
          }
          sourceString(sort['label'], 'sort.label');
        }
      }
    case 'getFavoriteComics':
      final page = sourceObject(result, 'favorite page');
      _positive(page['totalPages'], 'totalPages');
      for (final item in _list(page['items'], 'items')) {
        comic(item);
        final date = (item as Map)['addedAt'];
        if (date != null &&
            (date is! String || DateTime.tryParse(date) == null)) {
          throw const SourceException('invalidData', 'Invalid addedAt');
        }
      }
    case 'createFavoriteFolder':
      sourceString(sourceObject(result, 'created folder')['id'], 'folder.id');
    case 'renameFavoriteFolder' ||
        'deleteFavoriteFolder' ||
        'addFavorite' ||
        'removeFavorite' ||
        'reorderFavoriteFolders' ||
        'reorderFavoriteComics':
      if (result != null) {
        throw const SourceException(
          'invalidData',
          'Favorite mutations must return null after success',
        );
      }
    case 'getComic':
      comic(result);
    case 'search' || 'getList' || 'getChapters':
      final page = sourceObject(result, 'page');
      final items = _list(page['items'], 'page.items');
      if (method == 'getChapters' &&
          (!page.containsKey('nextCursor') ||
              (page['nextCursor'] != null &&
                  (page['nextCursor'] is! String ||
                      (page['nextCursor'] as String).isEmpty)))) {
        throw const SourceException(
          'invalidData',
          'nextCursor must be a string or null',
        );
      }
      if (page['totalPages'] != null) {
        _positive(page['totalPages'], 'totalPages');
      }
      num? lastOrder;
      final chapterIds = <String>{};
      for (final item in items) {
        if (method != 'getChapters') {
          comic(item);
        } else {
          final chapter = sourceObject(item, 'chapter');
          sourceString(chapter['id'], 'chapter.id');
          sourceString(chapter['title'], 'chapter.title');
          final order = chapter['order'];
          if (order is! num ||
              !order.isFinite ||
              (lastOrder != null && order < lastOrder) ||
              !chapterIds.add(chapter['id'] as String)) {
            throw const SourceException(
              'invalidData',
              'Chapters need unique IDs and ascending finite order',
            );
          }
          lastOrder = order;
          if (chapter['group'] != null) {
            final group = sourceObject(chapter['group'], 'group');
            sourceString(group['id'], 'group.id');
            sourceString(group['title'], 'group.title');
          }
        }
      }
    case 'getChapter':
      final chapter = sourceObject(result, 'chapter');
      sourceString(chapter['title'], 'chapter.title');
      final pages = _list(chapter['pages'], 'chapter.pages');
      if (pages.isEmpty) {
        throw const SourceException(
          'invalidData',
          'A chapter needs at least one page',
        );
      }
      final ids = <String>{};
      for (final value in pages) {
        final page = sourceObject(value, 'image page');
        final id = sourceString(page['id'], 'page.id');
        if (!ids.add(id)) {
          throw const SourceException('invalidData', 'Duplicate page id');
        }
      }
    case 'resolveImage' || 'resolveCover':
      final request = sourceObject(result, 'image request');
      _url(request['url']);
      if (request['headers'] != null) {
        final headers = sourceObject(request['headers'], 'headers');
        if (headers.values.any((value) => value is! String)) {
          throw const SourceException(
            'invalidData',
            'Header values must be strings',
          );
        }
      }
    case 'getCategories':
      for (final value in _list(result, 'categories')) {
        final group = sourceObject(value, 'category group');
        sourceString(group['title'], 'category group.title');
        for (final value in _list(group['items'], 'category group.items')) {
          final item = sourceObject(value, 'category item');
          sourceString(item['title'], 'category item.title');
          sourceObject(item['target'], 'category item.target');
        }
      }
    case 'getSettings':
      validateSourceSettings(result);
  }
}

void validateSourceSettings(Object? value) {
  final keys = <String>{};
  for (final item in _list(value, 'settings')) {
    final setting = sourceObject(item, 'setting');
    final key = sourceString(setting['key'], 'setting.key');
    if (key.length > 128) {
      throw const SourceException('invalidData', 'Setting key too long');
    }
    if (!keys.add(key)) {
      throw const SourceException('invalidData', 'Duplicate setting key');
    }
    sourceString(setting['label'], 'setting.label');
    if (!{
      'dropdown',
      'button',
      'textfield',
      'switch',
      'text',
    }.contains(setting['type'])) {
      throw const SourceException('invalidData', 'Unknown setting type');
    }
    for (final flag in ['secret', 'enabled']) {
      if (setting[flag] != null && setting[flag] is! bool) {
        throw SourceException('invalidData', '$flag must be boolean');
      }
    }
    if (setting['secret'] == true && setting['type'] != 'textfield') {
      throw const SourceException(
        'invalidData',
        'Only textfield can be secret',
      );
    }
    if (setting['type'] == 'dropdown') {
      final values = <String>{};
      for (final option in _list(setting['options'], 'options')) {
        final data = sourceObject(option, 'option');
        final id = sourceString(data['value'], 'option.value');
        if (!values.add(id)) {
          throw const SourceException('invalidData', 'Duplicate option value');
        }
        sourceString(data['label'], 'option.label');
      }
      if (values.isEmpty ||
          (setting['default'] != null &&
              !values.contains(setting['default']))) {
        throw const SourceException(
          'invalidData',
          'Invalid dropdown default or empty options',
        );
      }
    }
    if (setting['default'] != null) {
      if ((setting['type'] == 'textfield' && setting['default'] is! String) ||
          (setting['type'] == 'switch' && setting['default'] is! bool)) {
        throw const SourceException('invalidData', 'Invalid setting default');
      }
    }
  }
}

void validateSourceDescription(Map<String, Object?> description) {
  final methods = _list(description['methods'], 'methods');
  if (!methods.toSet().containsAll({
        'getComic',
        'getChapters',
        'getChapter',
        'resolveImage',
      }) ||
      methods.any((method) => !sourceMethods.contains(method))) {
    throw const SourceException('invalidPlugin', 'Invalid source methods');
  }
  if (methods.contains('getCategories') && !methods.contains('getList')) {
    throw const SourceException('invalidPlugin', 'Categories require getList');
  }
  final favorites = description['favorites'];
  if (favorites != null) {
    final options = sourceObject(favorites, 'favorites');
    if (!methods.contains('getFavoriteFolders') ||
        !methods.contains('getFavoriteComics')) {
      throw const SourceException(
        'invalidPlugin',
        'Favorites require read hooks',
      );
    }
    for (final flag in ['create', 'reorderFolders']) {
      if (options[flag] != null && options[flag] is! bool) {
        throw const SourceException('invalidPlugin', 'Invalid favorites flag');
      }
    }
    if ((options['create'] == true &&
            !methods.contains('createFavoriteFolder')) ||
        (options['reorderFolders'] == true &&
            !methods.contains('reorderFavoriteFolders'))) {
      throw const SourceException(
        'invalidPlugin',
        'Missing favorite mutation hook',
      );
    }
  }
  final listFilters = description['listFilters'];
  if (listFilters != null) {
    validateSourceSettings(listFilters);
    if ((listFilters as List).isNotEmpty && !methods.contains('getList')) {
      throw const SourceException(
        'invalidPlugin',
        'List filters require getList',
      );
    }
    if (listFilters.any((filter) => (filter as Map)['type'] != 'dropdown')) {
      throw const SourceException(
        'invalidData',
        'List filters must be dropdowns',
      );
    }
  }
  final searchFilters = description['searchFilters'];
  if (searchFilters != null) {
    validateSourceSettings(searchFilters);
    if ((searchFilters as List).isNotEmpty && !methods.contains('search')) {
      throw const SourceException(
        'invalidPlugin',
        'Search filters require search',
      );
    }
    if (searchFilters.any((filter) => (filter as Map)['type'] != 'dropdown')) {
      throw const SourceException(
        'invalidData',
        'Search filters must be dropdowns',
      );
    }
  }
  validateSourceSettings(description['settings']);
  if ((description['settings'] as List).any(
        (setting) => (setting as Map)['type'] == 'button',
      ) &&
      !methods.contains('onAction')) {
    throw const SourceException('invalidPlugin', 'Buttons require onAction');
  }
  final explore = _list(description['explore'], 'explore');
  if (explore.isNotEmpty && !methods.contains('getList')) {
    throw const SourceException(
      'invalidPlugin',
      'Explore targets require getList',
    );
  }
  final ids = <String>{};
  for (final value in explore) {
    final item = sourceObject(value, 'explore item');
    final id = sourceString(item['id'], 'explore.id');
    if (!ids.add(id)) {
      throw const SourceException('invalidData', 'Duplicate explore id');
    }
    sourceString(item['title'], 'explore.title');
    sourceObject(item['target'], 'explore.target');
    if (item['filters'] != null) {
      validateSourceSettings(item['filters']);
      if ((item['filters'] as List).any(
        (filter) => !{
          'dropdown',
          'textfield',
          'switch',
        }.contains((filter as Map)['type']),
      )) {
        throw const SourceException('invalidData', 'Invalid filter type');
      }
    }
  }
}

List<Object?> _list(Object? value, String label) {
  if (value is! List) {
    throw SourceException('invalidData', '$label must be an array');
  }
  return value;
}

void _positive(Object? value, String label) {
  if (value is! int || value <= 0) {
    throw SourceException('invalidData', '$label must be positive');
  }
}

void _url(Object? value) {
  final uri = Uri.tryParse(sourceString(value, 'url'));
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const SourceException(
      'invalidData',
      'Expected an HTTP(S) URL without credentials',
    );
  }
}
