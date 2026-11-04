import 'dart:convert';

import '../comics/seek.dart';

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
  'getCommentReplies',
  'resolveInput',
  'formatTagQuery',
  'getFavoriteStates',
  'setFavorite',
  'getComic',
  'getChapters',
  'getChapter',
  'getGallery',
  'getThumbnails',
  'onImageError',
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
void validateSourceResult(
  String method,
  Object? result, {
  String pagination = 'page',
}) {
  if (!{'page', 'cursor'}.contains(pagination)) {
    throw const SourceException('invalidData', 'Invalid pagination mode');
  }
  if ({'search', 'getList', 'getFavoriteComics'}.contains(method)) {
    final page = sourceObject(result, 'comic page');
    final navigation = ['position', 'prevCursor', 'seek'];
    if (pagination != 'cursor' && navigation.any((key) => page[key] != null)) {
      throw const SourceException(
        'invalidData',
        'Positioning requires cursor pagination',
      );
    }
    for (final key in ['position', 'prevCursor']) {
      if (page[key] != null) sourceString(page[key], key);
    }
    if (page['seek'] != null) {
      sourceString(page['position'], 'position');
      try {
        ComicSeekCapabilities.fromJson(sourceObject(page['seek'], 'seek'));
      } on FormatException catch (error) {
        throw SourceException('invalidData', error.message);
      }
    }
    if (page['singlePage'] == true &&
        navigation.any((key) => page[key] != null)) {
      throw const SourceException(
        'invalidData',
        'Single-page list has navigation',
      );
    }
  }
  void comic(Object? value) {
    final item = sourceObject(value, 'comic');
    sourceString(item['id'], 'comic.id');
    sourceString(item['title'], 'comic.title');
    if (item['coverUrl'] != null) _url(item['coverUrl']);
    for (final key in ['description', 'status', 'subtitle']) {
      if (item[key] != null && item[key] is! String) {
        throw SourceException(
          'invalidData',
          'comic.$key must be a string or null',
        );
      }
    }
    validateComicMetadata(item);
    if (item['tags'] != null) {
      for (final tag in _list(item['tags'], 'tags')) {
        final data = sourceObject(tag, 'tag');
        sourceString(data['kind'], 'tag.kind');
        sourceString(data['name'], 'tag.name');
        if (data.containsKey('group')) sourceString(data['group'], 'tag.group');
        if (data['translation'] != null) {
          final identity = sourceObject(data['translation'], 'tag.translation');
          sourceString(identity['namespace'], 'translation.namespace');
          sourceString(identity['name'], 'translation.name');
        }
        if (data['searchQuery'] != null) {
          sourceString(data['searchQuery'], 'tag.searchQuery');
        }
        if (data['listTarget'] != null) {
          _jsonValue(sourceObject(data['listTarget'], 'tag.listTarget'));
        }
        if ((data['searchQuery'] != null && data['listTarget'] != null) ||
            (data['kind'] == 'metadata' &&
                (data['searchQuery'] != null || data['listTarget'] != null))) {
          throw const SourceException('invalidData', 'Invalid tag navigation');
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
    case 'getComments' || 'getCommentReplies':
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
        if (comment['replyCount'] != null &&
            (comment['replyCount'] is! int ||
                (comment['replyCount'] as int) < 0)) {
          throw const SourceException('invalidData', 'Invalid reply count');
        }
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
      if (pagination == 'cursor') {
        _cursor(page);
      } else {
        _positive(page['totalPages'], 'totalPages');
      }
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
    case 'formatTagQuery':
      sourceString(result, 'tag query');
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
      if (method == 'getList' && page.containsKey('singlePage')) {
        if (page['singlePage'] is! bool) {
          throw const SourceException(
            'invalidData',
            'singlePage must be boolean',
          );
        }
        if (page['singlePage'] == true &&
            ((page['totalPages'] != null && page['totalPages'] != 1) ||
                page['nextCursor'] != null)) {
          throw const SourceException(
            'invalidData',
            'Single-page list has conflicting pagination',
          );
        }
      }
      if (method == 'getChapters' || pagination == 'cursor') _cursor(page);
      if (pagination != 'cursor' && page['totalPages'] != null) {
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
    case 'getChapter' || 'getGallery':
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
    case 'getThumbnails':
      final page = sourceObject(result, 'thumbnails');
      _cursor(page);
      final ids = <String>{};
      for (final value in _list(page['items'], 'thumbnails.items')) {
        final item = sourceObject(value, 'thumbnail');
        if (!ids.add(sourceString(item['id'], 'thumbnail.id'))) {
          throw const SourceException('invalidData', 'Duplicate thumbnail id');
        }
        _nonnegative(item['pageIndex'], 'pageIndex');
        if (item['chapterId'] != null) {
          sourceString(item['chapterId'], 'chapterId');
        }
        final image = sourceObject(item['image'], 'thumbnail.image');
        validateImageRequest(image);
        if (image['crop'] != null) {
          final crop = sourceObject(image['crop'], 'crop');
          for (final key in ['x', 'y']) {
            _nonnegative(crop[key], 'crop.$key');
          }
          for (final key in ['width', 'height']) {
            _positive(crop[key], 'crop.$key');
          }
        }
      }
    case 'onImageError':
      if (result != null) validateImageRequest(result);
    case 'resolveImage' || 'resolveCover':
      validateImageRequest(result);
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

/// Shared, offline parsing for source-declared server address settings.
/// Never silently discard credentials, queries, fragments or deployment paths.
String normalizeSourceAddress(String value, {bool allowPath = false}) {
  const invalid = SourceException('invalidData', '请输入有效的 HTTP(S) 服务器地址');
  final input = value.trim();
  if (input.isEmpty || RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(input)) {
    throw invalid;
  }
  final url = input.contains('://') ? input : 'https://$input';
  final match = RegExp(
    r'^https?://([^/?#]+)(/[^?#]*)?$',
    caseSensitive: false,
  ).firstMatch(url);
  if (match == null || match[1]!.contains('@')) throw invalid;
  final authority = match[1]!;
  if (!RegExp(
    r'^(\[[0-9a-f:.]+\]|[a-z0-9.-]+)(:\d+)?$',
    caseSensitive: false,
  ).hasMatch(authority)) {
    throw invalid;
  }
  final Uri uri;
  try {
    uri = Uri.parse(url);
    if (uri.host.isEmpty || uri.port < 1 || uri.port > 65535) throw invalid;
  } on FormatException {
    throw invalid;
  }
  if (!uri.host.contains(':')) {
    final host = uri.host.endsWith('.')
        ? uri.host.substring(0, uri.host.length - 1)
        : uri.host;
    if (host.length > 253 ||
        host
            .split('.')
            .any(
              (label) =>
                  label.isEmpty ||
                  label.length > 63 ||
                  !RegExp(
                    r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$',
                    caseSensitive: false,
                  ).hasMatch(label),
            )) {
      throw invalid;
    }
    if (RegExp(r'^[0-9.]+$').hasMatch(host) &&
        (host.split('.').length != 4 ||
            host.split('.').any((part) => (int.tryParse(part) ?? 256) > 255))) {
      throw invalid;
    }
  }
  // Check before Uri can normalize away traversal segments.
  final path = (match[2] ?? '').replaceFirst(RegExp(r'/+$'), '');
  if (RegExp(
    r'(?:^|/)\.{1,2}(?:/|$)|%2e|%2f|%5c',
    caseSensitive: false,
  ).hasMatch(path)) {
    throw invalid;
  }
  if (!allowPath && path.isNotEmpty) {
    throw const SourceException('invalidData', '服务器地址不能包含部署路径');
  }
  return '${uri.origin}$path';
}

/// Returns the value consumed by both persistence and source settings.get.
Object? normalizeSourceSetting(Map<String, Object?> setting, Object? value) {
  if (setting['address'] == null || value == null) return value;
  if (value is! String) {
    throw const SourceException('invalidData', 'Expected text');
  }
  return normalizeSourceAddress(
    value,
    allowPath: (setting['address'] as Map)['allowPath'] == true,
  );
}

void validateSourceSettings(Object? value, {bool allowMultiselect = false}) {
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
      if (allowMultiselect) 'multiselect',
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
    if (setting.containsKey('address')) {
      final address = sourceObject(setting['address'], 'setting.address');
      if (setting['type'] != 'textfield' ||
          setting['secret'] == true ||
          address.keys.any((key) => key != 'allowPath') ||
          (address.containsKey('allowPath') && address['allowPath'] is! bool)) {
        throw const SourceException(
          'invalidData',
          'Invalid server address declaration',
        );
      }
      final initial = setting['default'];
      if (initial != null && initial != '') {
        normalizeSourceSetting(setting, initial);
      }
    }
    final role = setting['role'];
    if (role != null &&
        (setting['type'] != 'button' || !{'login', 'logout'}.contains(role))) {
      throw const SourceException('invalidData', 'Invalid action role');
    }
    if (setting.containsKey('loggedIn') &&
        (role != 'login' || setting['loggedIn'] is! bool)) {
      throw const SourceException('invalidData', 'Invalid login state');
    }
    if (role == 'login' && setting['loggedIn'] is! bool) {
      throw const SourceException('invalidData', 'Login must declare loggedIn');
    }
    if (setting.containsKey('registerUrl')) {
      if (role != 'login') {
        throw const SourceException(
          'invalidData',
          'Only login can declare registerUrl',
        );
      }
      _url(setting['registerUrl']);
    }
    if (setting.containsKey('form') && role != 'login') {
      throw const SourceException(
        'invalidData',
        'Only login can declare a form',
      );
    }
    if (setting.containsKey('actionLabel')) {
      if (setting['type'] != 'button' || role != null) {
        throw const SourceException('invalidData', 'Invalid actionLabel');
      }
      sourceString(setting['actionLabel'], 'setting.actionLabel');
    }
    if (setting.containsKey('icon') &&
        (setting['type'] != 'button' ||
            !{
              'refresh',
              'check',
              'login',
              'logout',
              'play',
            }.contains(setting['icon']))) {
      throw const SourceException('invalidData', 'Invalid action icon');
    }
    if (setting['type'] == 'dropdown' || setting['type'] == 'multiselect') {
      final values = <String>{};
      for (final option in _list(setting['options'], 'options')) {
        final data = sourceObject(option, 'option');
        final id = sourceString(data['value'], 'option.value');
        if (!values.add(id)) {
          throw const SourceException('invalidData', 'Duplicate option value');
        }
        sourceString(data['label'], 'option.label');
      }
      final defaultValue = setting['default'];
      final validDefault = setting['type'] == 'multiselect'
          ? defaultValue is List &&
                defaultValue.every((v) => v is String && values.contains(v)) &&
                defaultValue.toSet().length == defaultValue.length
          : defaultValue is String && values.contains(defaultValue);
      if (values.isEmpty || (setting.containsKey('default') && !validDefault)) {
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
  final settings = (value as List).cast<Map>();
  final logins = settings.where((item) => item['role'] == 'login').toList();
  if (logins.length > 1 ||
      (settings.any((item) => item['role'] == 'logout') && logins.isEmpty)) {
    throw const SourceException('invalidData', 'Invalid account actions');
  }
  for (final login in logins) {
    final form = _list(login['form'] ?? [], 'login.form');
    final used = <String>{};
    for (final raw in form) {
      final key = sourceString(raw, 'login.form key');
      final matches = settings.where((item) => item['key'] == key);
      if (!used.add(key) ||
          matches.isEmpty ||
          matches.single['role'] != null ||
          !{'textfield', 'button', 'text'}.contains(matches.single['type'])) {
        throw const SourceException('invalidData', 'Invalid login form item');
      }
    }
  }
}

void validateSourceDescription(Map<String, Object?> description) {
  final methods = _list(description['methods'], 'methods');
  final readingMode = description['readingMode'] ?? 'chapters';
  if (methods.contains('getChapters') != methods.contains('getChapter')) {
    throw const SourceException(
      'invalidPlugin',
      'Chapter hooks must be paired',
    );
  }
  if (!{'chapters', 'gallery'}.contains(readingMode) ||
      (readingMode == 'gallery'
          ? !methods.contains('getGallery')
          : !methods.toSet().containsAll({'getChapters', 'getChapter'}))) {
    throw const SourceException('invalidPlugin', 'Missing reading mode hooks');
  }
  if (description['tagSystem'] != null && description['tagSystem'] != 'ehtag') {
    throw const SourceException('invalidPlugin', 'Invalid tagSystem');
  }
  if (methods.contains('formatTagQuery') &&
      (description['tagSystem'] != 'ehtag' || !methods.contains('search'))) {
    throw const SourceException(
      'invalidPlugin',
      'Tag query formatting requires ehtag search',
    );
  }
  if (description['filterScope'] != null &&
      !{'page', 'source'}.contains(description['filterScope'])) {
    throw const SourceException('invalidPlugin', 'Invalid filterScope');
  }
  if (description['pagination'] != null) {
    final modes = sourceObject(description['pagination'], 'pagination');
    for (final entry in modes.entries) {
      if (!{'search', 'getList', 'getFavoriteComics'}.contains(entry.key) ||
          !methods.contains(entry.key) ||
          !{'page', 'cursor'}.contains(entry.value)) {
        throw const SourceException(
          'invalidPlugin',
          'Invalid pagination declaration',
        );
      }
    }
  }
  if (!methods.toSet().containsAll({'getComic', 'resolveImage'}) ||
      methods.any((method) => !sourceMethods.contains(method))) {
    throw const SourceException('invalidPlugin', 'Invalid source methods');
  }
  if (methods.contains('getCommentReplies') &&
      !methods.contains('getComments')) {
    throw const SourceException('invalidPlugin', 'Replies require getComments');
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
    validateSourceFilters(listFilters);
    if ((listFilters as List).isNotEmpty && !methods.contains('getList')) {
      throw const SourceException(
        'invalidPlugin',
        'List filters require getList',
      );
    }
    if (listFilters.any(
      (filter) =>
          !{'dropdown', 'multiselect'}.contains((filter as Map)['type']),
    )) {
      throw const SourceException(
        'invalidData',
        'List filters must be dropdown or multiselect',
      );
    }
  }
  final searchFilters = description['searchFilters'];
  if (searchFilters != null) {
    validateSourceFilters(searchFilters);
    if ((searchFilters as List).isNotEmpty && !methods.contains('search')) {
      throw const SourceException(
        'invalidPlugin',
        'Search filters require search',
      );
    }
    if (searchFilters.any(
      (filter) =>
          !{'dropdown', 'multiselect'}.contains((filter as Map)['type']),
    )) {
      throw const SourceException(
        'invalidData',
        'Search filters must be dropdown or multiselect',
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
      validateSourceSettings(item['filters'], allowMultiselect: true);
      if ((item['filters'] as List).any(
        (filter) => !{
          'dropdown',
          'multiselect',
          'textfield',
          'switch',
        }.contains((filter as Map)['type']),
      )) {
        throw const SourceException('invalidData', 'Invalid filter type');
      }
    }
  }
}

void validateSourceListRequest(
  String method,
  Map<String, Object?> args, {
  required String pagination,
}) {
  if (!{'search', 'getList', 'getFavoriteComics'}.contains(method) ||
      !args.containsKey('seek')) {
    return;
  }
  if (pagination != 'cursor' ||
      args.containsKey('cursor') ||
      args.containsKey('page')) {
    throw const SourceException(
      'invalidData',
      'Seek is exclusive with page/cursor',
    );
  }
  try {
    ComicSeekRequest.fromJson(sourceObject(args['seek'], 'seek'));
  } on SourceException {
    rethrow;
  } catch (_) {
    throw const SourceException('invalidData', 'Invalid list seek request');
  }
}

String sourcePagination(Map<String, Object?> description, String method) =>
    (description['pagination'] as Map?)?[method] as String? ?? 'page';

void _cursor(Map<String, Object?> page) {
  if (!page.containsKey('nextCursor') ||
      (page['nextCursor'] != null &&
          (page['nextCursor'] is! String ||
              (page['nextCursor'] as String).isEmpty))) {
    throw const SourceException(
      'invalidData',
      'nextCursor must be a non-empty string or null',
    );
  }
}

void _nonnegative(Object? value, String label) {
  if (value is! int || value < 0) {
    throw SourceException(
      'invalidData',
      '$label must be a nonnegative integer',
    );
  }
}

void validateComicMetadata(Map data) {
  for (final field in ['subtitle', 'footer']) {
    if (data[field] != null && data[field] is! String) {
      throw SourceException('invalidData', '$field must be a string or null');
    }
  }
  if (data['listSubtitleTagGroup'] != null) {
    sourceString(data['listSubtitleTagGroup'], 'listSubtitleTagGroup');
  }
  if (data['listHiddenTagGroups'] != null) {
    for (final group in _list(
      data['listHiddenTagGroups'],
      'listHiddenTagGroups',
    )) {
      sourceString(group, 'listHiddenTagGroups entry');
    }
  }
  if (data['badge'] != null) {
    final badge = sourceObject(data['badge'], 'badge');
    sourceString(badge['text'], 'badge.text');
    if (badge['tagGroup'] != null) {
      sourceString(badge['tagGroup'], 'badge.tagGroup');
    }
  }
  if (data['readingMode'] != null &&
      !{'gallery', 'chapters'}.contains(data['readingMode'])) {
    throw const SourceException('invalidData', 'Invalid comic readingMode');
  }
  if (data['rating'] != null) {
    final rating = sourceObject(data['rating'], 'rating');
    final value = rating['value'];
    final max = rating['max'];
    if (value is! num ||
        max is! num ||
        !value.isFinite ||
        !max.isFinite ||
        max <= 0 ||
        value < 0 ||
        value > max) {
      throw const SourceException('invalidData', 'Invalid rating range');
    }
    if (rating.containsKey('count')) {
      _nonnegative(rating['count'], 'rating.count');
    }
  }
}

void validateImageRequest(Object? value) {
  final request = sourceObject(value, 'image request');
  _url(request['url']);
  if (request['headers'] != null &&
      sourceObject(
        request['headers'],
        'headers',
      ).values.any((v) => v is! String)) {
    throw const SourceException('invalidData', 'Header values must be strings');
  }
  if (request.containsKey('retryContext')) _jsonValue(request['retryContext']);
}

void _jsonValue(Object? value) {
  if (value == null ||
      value is String ||
      value is bool ||
      (value is num && value.isFinite)) {
    return;
  }
  if (value is List) {
    for (final item in value) {
      _jsonValue(item);
    }
    return;
  }
  if (value is Map && value.keys.every((k) => k is String)) {
    for (final item in value.values) {
      _jsonValue(item);
    }
    return;
  }
  throw const SourceException('invalidData', 'Expected finite JSON value');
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
  validateSourceSettings(value, allowMultiselect: true);
  if ((value as List).any(
    (item) => !{'dropdown', 'multiselect'}.contains((item as Map)['type']),
  )) {
    throw const SourceException(
      'invalidData',
      'Filters must be dropdown or multiselect',
    );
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
