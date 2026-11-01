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
  'getHome',
  'getListFilters',
  'getComments',
  'resolveInput',
  'getFavoriteStates',
  'setFavorite',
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
    for (final key in ['viewCount', 'likeCount']) {
      final count = item[key];
      if (count != null &&
          !(count is int && count >= 0) &&
          !(count is String && count.trim().isNotEmpty)) {
        throw SourceException('invalidData', 'Invalid comic.$key');
      }
    }
    if (item['updatedAt'] != null) validateSourceDate(item['updatedAt']);
    if (item['tags'] != null) {
      for (final tag in _list(item['tags'], 'tags')) {
        final data = sourceObject(tag, 'tag');
        sourceString(data['kind'], 'tag.kind');
        sourceString(data['name'], 'tag.name');
        if (data.containsKey('group')) sourceString(data['group'], 'tag.group');
        if (data['searchQuery'] != null) {
          sourceString(data['searchQuery'], 'tag.searchQuery');
        }
      }
    }
  }

  switch (method) {
    case 'getHome':
      final ids = <String>{};
      for (final value in _list(
        sourceObject(result, 'home')['sections'],
        'sections',
      )) {
        final section = sourceObject(value, 'section');
        if (!ids.add(sourceString(section['id'], 'section.id'))) {
          throw const SourceException('invalidData', 'Duplicate home section');
        }
        sourceString(section['title'], 'section.title');
        for (final value in _list(section['comics'], 'section.comics')) {
          comic(value);
        }
        if (section['more'] != null) {
          sourceObject(section['more'], 'section.more');
        }
      }
    case 'getListFilters':
      validateSourceFilters(result);
    case 'resolveInput':
      if (result != null) {
        sourceString(sourceObject(result, 'identity')['comicId'], 'comicId');
      }
    case 'getFavoriteStates':
      final ids = <String>{};
      for (final value in _list(result, 'favorite states')) {
        final state = sourceObject(value, 'favorite state');
        if (!ids.add(sourceString(state['comicId'], 'comicId')) ||
            !state.containsKey('isFavorited') ||
            (state['isFavorited'] != null && state['isFavorited'] is! bool)) {
          throw const SourceException('invalidData', 'Invalid favorite state');
        }
        if (state['folderIds'] != null) {
          final folders = _list(state['folderIds'], 'folderIds');
          for (final id in folders) {
            sourceString(id, 'folderId');
          }
          if (folders.toSet().length != folders.length ||
              (state['isFavorited'] == false && folders.isNotEmpty) ||
              (state['isFavorited'] == null && folders.isNotEmpty)) {
            throw const SourceException(
              'invalidData',
              'Inconsistent favorite folders',
            );
          }
        }
      }
    case 'setFavorite':
      if (result != null) {
        throw const SourceException(
          'invalidData',
          'setFavorite must return null',
        );
      }
    case 'getComments':
      final page = sourceObject(result, 'comments');
      _positive(page['totalPages'], 'totalPages');
      final ids = <String>{};
      for (final value in _list(page['items'], 'comments.items')) {
        final comment = sourceObject(value, 'comment');
        if (!ids.add(sourceString(comment['id'], 'comment.id'))) {
          throw const SourceException('invalidData', 'Duplicate comment');
        }
        sourceString(comment['author'], 'comment.author');
        sourceString(comment['content'], 'comment.content');
        if (comment['timeText'] != null) {
          sourceString(comment['timeText'], 'comment.timeText');
        }
        if (comment['createdAt'] != null) {
          validateSourceDate(comment['createdAt']);
        }
        if (comment['avatarUrl'] != null) _url(comment['avatarUrl']);
      }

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
          if (!{'rename', 'delete', 'add', 'remove'}.contains(capability)) {
            throw const SourceException(
              'invalidData',
              'Invalid folder capability',
            );
          }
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
        'removeFavorite':
      if (result != null) {
        throw const SourceException(
          'invalidData',
          'Favorite mutations must return null after success',
        );
      }
    case 'getComic':
      comic(result);
      final related = (result as Map)['related'];
      if (related != null) {
        for (final value in _list(related, 'related')) {
          comic(value);
        }
      }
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
  if (methods.contains('getListFilters') && !methods.contains('getList')) {
    throw const SourceException(
      'invalidPlugin',
      'Dynamic filters require getList',
    );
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
    if (options['membership'] != null &&
        !{'single', 'multiple'}.contains(options['membership'])) {
      throw const SourceException(
        'invalidPlugin',
        'Invalid favorite membership',
      );
    }
    if (options['membership'] == 'single' &&
        (!methods.contains('getFavoriteStates') ||
            !methods.contains('setFavorite'))) {
      throw const SourceException(
        'invalidPlugin',
        'Single favorites require state and set hooks',
      );
    }
    if (options['folders'] is! bool) {
      throw const SourceException(
        'invalidPlugin',
        'Favorites must declare whether folders are supported',
      );
    }
    if (options['folders'] == false && options['create'] == true) {
      throw const SourceException(
        'invalidPlugin',
        'Flat favorites cannot create folders',
      );
    }
    if (options['create'] != null && options['create'] is! bool) {
      throw const SourceException('invalidPlugin', 'Invalid favorites flag');
    }
    if (options['create'] == true &&
        !methods.contains('createFavoriteFolder')) {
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

void validateSourceFilters(Object? value) {
  validateSourceSettings(value);
  if ((value as List).any((item) => (item as Map)['type'] != 'dropdown')) {
    throw const SourceException('invalidData', 'Filters must be dropdowns');
  }
}

/// Dates must carry a timezone. No locale-dependent server date strings.
void validateSourceDate(Object? value) {
  if (value is! String ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}T.*(?:Z|[+-]\d{2}:\d{2})$').hasMatch(value) ||
      DateTime.tryParse(value) == null) {
    throw const SourceException(
      'invalidData',
      'Expected ISO date-time with timezone',
    );
  }
}
