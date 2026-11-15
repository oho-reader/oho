import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';
import 'package:oho/domain/source_display.dart';

const sourceMethods = {
  'getHome',
  'getListFilters',
  'getComments',
  'getCommentReplies',
  'setLike',
  'resolveInput',
  'formatTagQuery',
  'getFavoriteStates',
  'setFavorite',
  'getComic',
  'getRecommendations',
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
  'removeFavoriteRecords',
  'getSettings',
  'onAction',
  'onSettingChanged',
};

/// Validate plugin results before any presentation or persistence consumes them.
void validateSourceResult(
  String method,
  Object? result, {
  String pagination = 'page',
  SourceDisplay? display,
  String readingMode = 'chapters',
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
    if (item['coverUrl'] != null) validateSourceUrl(item['coverUrl']);
    for (final key in ['description', 'status']) {
      if (item[key] != null && item[key] is! String) {
        throw SourceException(
          'invalidData',
          'comic.$key must be a string or null',
        );
      }
    }
    const removed = {
      'subtitle',
      'tags',
      'footer',
      'badge',
      'rating',
      'listSubtitleTagGroups',
      'listHiddenTagGroups',
      'related',
    };
    if (item.keys.any(removed.contains)) {
      throw const SourceException(
        'invalidData',
        'Legacy display properties are not supported',
      );
    }
    if (item.containsKey('observed') && item['observed'] is! bool) {
      throw const SourceException('invalidData', 'observed must be boolean');
    }
    validateComicMetadata(item);
    if (display == null) {
      throw const SourceException(
        'invalidData',
        'Comic results require a display declaration',
      );
    }
    display.validateFields(
      sourceObject(item['fields'], 'comic.fields'),
      method: method,
    );
  }

  switch (method) {
    case 'getHome':
      final ids = <String>{};
      for (final value in sourceList(
        sourceObject(result, 'home')['sections'],
        'sections',
      )) {
        final section = sourceObject(value, 'section');
        if (!ids.add(sourceString(section['id'], 'section.id'))) {
          throw const SourceException('invalidData', 'Duplicate home section');
        }
        sourceString(section['title'], 'section.title');
        for (final value in sourceList(section['comics'], 'section.comics')) {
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
      for (final value in sourceList(result, 'favorite states')) {
        final state = sourceObject(value, 'favorite state');
        if (!ids.add(sourceString(state['comicId'], 'comicId')) ||
            !state.containsKey('isFavorited') ||
            (state['isFavorited'] != null && state['isFavorited'] is! bool)) {
          throw const SourceException('invalidData', 'Invalid favorite state');
        }
        if (state['folderIds'] != null) {
          final folders = sourceList(state['folderIds'], 'folderIds');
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
    case 'setLike':
      final state = sourceObject(result, 'like result');
      if (state['isLiked'] is! bool) {
        throw const SourceException('invalidData', 'isLiked must be boolean');
      }
      validateComicMetadata(state);
    case 'setFavorite':
      if (result != null) {
        throw const SourceException(
          'invalidData',
          'setFavorite must return null',
        );
      }
    case 'getComments' || 'getCommentReplies':
      final page = sourceObject(result, 'comments');
      validatePositive(page['totalPages'], 'totalPages');
      final ids = <String>{};
      for (final value in sourceList(page['items'], 'comments.items')) {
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
        if (comment['avatarUrl'] != null) {
          validateSourceUrl(comment['avatarUrl']);
        }
        if (comment['replyCount'] != null &&
            (comment['replyCount'] is! int ||
                (comment['replyCount'] as int) < 0)) {
          throw const SourceException('invalidData', 'Invalid reply count');
        }
      }

    case 'getFavoriteFolders':
      final ids = <String>{};
      for (final value in sourceList(result, 'favorite folders')) {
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
        for (final capability in sourceList(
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
        validatePositive(page['totalPages'], 'totalPages');
      }
      for (final item in sourceList(page['items'], 'items')) {
        comic(item);
        final data = item as Map;
        if (data.containsKey('favoriteId')) {
          sourceString(data['favoriteId'], 'favoriteId');
        }
        final date = data['addedAt'];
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
        'removeFavoriteRecords':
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
      final detail = result as Map;
      final mode = detail['readingMode'] ?? readingMode;
      if (mode == 'chapters') {
        final chapters = sourceList(detail['chapters'], 'chapters');
        num? lastOrder;
        final ids = <String>{};
        final groups = <String, String>{};
        for (final value in chapters) {
          final chapter = sourceObject(value, 'chapter');
          final id = sourceString(chapter['id'], 'chapter.id');
          sourceString(chapter['title'], 'chapter.title');
          final order = chapter['order'];
          if (order is! num ||
              !order.isFinite ||
              (lastOrder != null && order < lastOrder) ||
              !ids.add(id)) {
            throw const SourceException(
              'invalidData',
              'Chapters need unique IDs and ascending finite order',
            );
          }
          lastOrder = order;
          if (chapter['group'] != null) {
            final group = sourceObject(chapter['group'], 'group');
            final groupId = sourceString(group['id'], 'group.id');
            final title = sourceString(group['title'], 'group.title');
            if (groups.containsKey(groupId) && groups[groupId] != title) {
              throw const SourceException(
                'invalidData',
                'Inconsistent chapter group title',
              );
            }
            groups[groupId] = title;
          }
        }
      } else if (mode != 'gallery' || detail.containsKey('chapters')) {
        throw const SourceException(
          'invalidData',
          'Gallery details must omit chapters',
        );
      }
    case 'getRecommendations':
      for (final item in sourceList(
        sourceObject(result, 'recommendations')['items'],
        'items',
      )) {
        comic(item);
      }
    case 'search' || 'getList':
      final page = sourceObject(result, 'page');
      final items = sourceList(page['items'], 'page.items');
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
      if (pagination == 'cursor') _cursor(page);
      if (pagination != 'cursor' && page['totalPages'] != null) {
        validatePositive(page['totalPages'], 'totalPages');
      }
      for (final item in items) {
        comic(item);
      }
    case 'getChapter' || 'getGallery':
      final chapter = sourceObject(result, 'chapter');
      sourceString(chapter['title'], 'chapter.title');
      final pages = sourceList(chapter['pages'], 'chapter.pages');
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
      for (final value in sourceList(page['items'], 'thumbnails.items')) {
        final item = sourceObject(value, 'thumbnail');
        if (!ids.add(sourceString(item['id'], 'thumbnail.id'))) {
          throw const SourceException('invalidData', 'Duplicate thumbnail id');
        }
        validateNonnegative(item['pageIndex'], 'pageIndex');
        if (item['chapterId'] != null) {
          sourceString(item['chapterId'], 'chapterId');
        }
        final image = sourceObject(item['image'], 'thumbnail.image');
        validateImageRequest(image);
        if (image['crop'] != null) {
          final crop = sourceObject(image['crop'], 'crop');
          for (final key in ['x', 'y']) {
            validateNonnegative(crop[key], 'crop.$key');
          }
          for (final key in ['width', 'height']) {
            validatePositive(crop[key], 'crop.$key');
          }
        }
      }
    case 'onImageError':
      if (result != null) validateImageRequest(result);
    case 'resolveImage' || 'resolveCover':
      validateImageRequest(result);
    case 'getCategories':
      for (final value in sourceList(result, 'categories')) {
        final group = sourceObject(value, 'category group');
        sourceString(group['title'], 'category group.title');
        for (final value in sourceList(
          group['items'],
          'category group.items',
        )) {
          final item = sourceObject(value, 'category item');
          sourceString(item['title'], 'category item.title');
          sourceObject(item['target'], 'category item.target');
        }
      }
    case 'getSettings':
      validateSettingDeclarations(result);
  }
}

void validateSourceDescription(Map<String, Object?> description) {
  final methods = sourceList(description['methods'], 'methods');
  final display = SourceDisplay.fromJson(
    sourceObject(description['display'], 'display'),
  );
  final hooks = methods.where(comicReturningMethods.contains).toSet();
  if (display.capabilities.length != hooks.length ||
      !hooks.containsAll(display.capabilities.keys)) {
    throw const SourceException(
      'invalidPlugin',
      'Display capabilities must match implemented comic hooks',
    );
  }
  for (final field in display.fields.values) {
    if ((field.action == 'search' && !methods.contains('search')) ||
        (field.action == 'list' && !methods.contains('getList'))) {
      throw const SourceException(
        'invalidPlugin',
        'Display action requires its hook',
      );
    }
  }
  final readingMode = description['readingMode'] ?? 'chapters';
  if (!{'chapters', 'gallery'}.contains(readingMode) ||
      (readingMode == 'gallery'
          ? !methods.contains('getGallery')
          : !methods.contains('getChapter'))) {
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
        'FavoritesRepository require read hooks',
      );
    }
    if (options['membership'] != null &&
        !{'single', 'multiple'}.contains(options['membership'])) {
      throw const SourceException(
        'invalidPlugin',
        'Invalid favorite membership',
      );
    }
    final state = options['state'];
    if (state != null && !{'membership', 'presence', 'none'}.contains(state)) {
      throw const SourceException(
        'invalidPlugin',
        'Invalid favorite state capability',
      );
    }
    if (state == 'presence' && options['membership'] != 'single') {
      throw const SourceException(
        'invalidPlugin',
        'Presence favorites require single membership',
      );
    }
    if (state != null &&
        state != 'none' &&
        !methods.contains('getFavoriteStates')) {
      throw const SourceException(
        'invalidPlugin',
        'Favorite state capability requires a state hook',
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
        'FavoritesRepository must declare whether folders are supported',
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
  validateSettingDeclarations(description['settings']);
  if ((description['settings'] as List).any(
        (setting) => (setting as Map)['type'] == 'button',
      ) &&
      !methods.contains('onAction')) {
    throw const SourceException('invalidPlugin', 'Buttons require onAction');
  }
  final explore = sourceList(description['explore'], 'explore');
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
      validateSettingDeclarations(item['filters'], allowMultiselect: true);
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

void validateImageRequest(Object? value) {
  final request = sourceObject(value, 'image request');
  validateSourceUrl(request['url']);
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
