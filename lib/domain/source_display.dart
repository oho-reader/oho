import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

const comicReturningMethods = {
  'getComic',
  'getHome',
  'search',
  'getList',
  'getFavoriteComics',
};

Never _invalid(String message) => throw SourceException('invalidData', message);
void _keys(Map data, Set<String> allowed) {
  if (data.keys.any((key) => !allowed.contains(key))) {
    _invalid('Unknown display property');
  }
}

class SourceDisplayField {
  SourceDisplayField.fromJson(Map data)
    : label = sourceString(data['label'], 'field.label'),
      type = sourceString(data['type'], 'field.type'),
      action = sourceString(data['action'], 'field.action'),
      role = data.containsKey('role')
          ? sourceString(data['role'], 'field.role')
          : null {
    _keys(data, {'label', 'type', 'action', 'role'});
    if (!{'text', 'rating'}.contains(type) ||
        !{'none', 'search', 'list'}.contains(action) ||
        (role != null && role != 'author') ||
        (type == 'rating' && (action != 'none' || role != null))) {
      _invalid('Invalid display field declaration');
    }
  }
  final String label, type, action;
  final String? role;
  Map<String, Object?> toJson() => {
    'label': label,
    'type': type,
    'action': action,
    if (role != null) 'role': role,
  };
}

class SourceListDisplay {
  SourceListDisplay(this.slots);
  final Map<String, List<String>> slots;
  List<String> get subtitle => slots['subtitle']!;
  List<String> get tags => slots['tags']!;
  List<String> get stats => slots['stats']!;
  List<String> get badge => slots['badge']!;
  List<String> get rating => slots['rating']!;
  Map<String, Object?> toJson() => slots;
}

class SourceDisplay {
  static final empty = SourceDisplay.fromJson({
    'fields': <String, Object?>{},
    'list': <String, Object?>{},
    'detail': <String>[],
    'capabilities': <String, Object?>{},
  });

  SourceDisplay._(this.fields, this.list, this.detail, this.capabilities);
  factory SourceDisplay.fromJson(Map data) {
    _keys(data, {'fields', 'list', 'detail', 'capabilities'});
    final fields = <String, SourceDisplayField>{};
    for (final entry in sourceObject(
      data['fields'],
      'display.fields',
    ).entries) {
      sourceString(entry.key, 'field id');
      fields[entry.key] = SourceDisplayField.fromJson(
        sourceObject(entry.value, 'field'),
      );
    }
    List<String> ids(Object? raw, String label) {
      final values = [
        for (final value in sourceList(raw, label)) sourceString(value, label),
      ];
      if (values.toSet().length != values.length ||
          values.any((id) => !fields.containsKey(id))) {
        _invalid('Invalid field references in $label');
      }
      return List.unmodifiable(values);
    }

    final plan = sourceObject(data['list'], 'display.list');
    const slots = {'subtitle', 'tags', 'stats', 'badge', 'rating'};
    _keys(plan, slots);
    final list = <String, List<String>>{};
    final used = <String>{};
    for (final slot in slots) {
      list[slot] = ids(plan.containsKey(slot) ? plan[slot] : [], 'list.$slot');
      for (final id in list[slot]!) {
        if (!used.add(id) ||
            fields[id]!.type != (slot == 'rating' ? 'rating' : 'text')) {
          _invalid('Invalid list renderer or repeated field');
        }
      }
    }
    if (list['badge']!.length > 1 || list['rating']!.length > 1) {
      _invalid('Only one badge and one rating field are allowed');
    }
    final capabilities = <String, List<String>>{};
    for (final entry in sourceObject(
      data['capabilities'],
      'display.capabilities',
    ).entries) {
      if (!comicReturningMethods.contains(entry.key)) {
        _invalid('Unknown capability hook');
      }
      capabilities[entry.key] = ids(entry.value, 'capability');
    }
    return SourceDisplay._(
      Map.unmodifiable(fields),
      SourceListDisplay(Map.unmodifiable(list)),
      ids(data['detail'], 'display.detail'),
      Map.unmodifiable(capabilities),
    );
  }
  final Map<String, SourceDisplayField> fields;
  final SourceListDisplay list;
  final List<String> detail;
  final Map<String, List<String>> capabilities;
  Map<String, Object?> toJson() => {
    'fields': {for (final e in fields.entries) e.key: e.value.toJson()},
    'list': list.toJson(),
    'detail': detail,
    'capabilities': capabilities,
  };

  void validateFields(Map data, {String? method, bool related = false}) {
    if (data.length != fields.length ||
        data.keys.any((key) => !fields.containsKey(key))) {
      _invalid('Comic fields must exactly match the display declaration');
    }
    final hook = related && capabilities.containsKey('getList')
        ? 'getList'
        : method;
    final supported = hook == null
        ? fields.keys
        : capabilities[hook] ?? const <String>[];
    for (final entry in fields.entries) {
      if (!data.containsKey(entry.key)) _invalid('Missing comic field');
      final field = ComicField.fromJson(
        sourceObject(data[entry.key], 'comic field'),
      );
      if (!supported.contains(entry.key) && field.state != 'unavailable') {
        _invalid('Unsupported field must be unavailable');
      }
      for (final item in field.items) {
        if (entry.value.type == 'rating') {
          if (item.rating == null || field.items.length != 1) {
            _invalid('Rating requires exactly one rating item');
          }
        } else {
          if (item.text == null ||
              item.rating != null ||
              (entry.value.action == 'search'
                  ? item.query == null || item.target != null
                  : entry.value.action == 'list'
                  ? item.target == null || item.query != null
                  : item.target != null || item.query != null)) {
            _invalid('Display item does not match field type/action');
          }
        }
      }
    }
  }

  List<String> authorNames(ComicSummary summary) => [
    for (final entry in fields.entries)
      if (entry.value.role == 'author' &&
          summary.fields[entry.key]?.state == 'value')
        for (final item
            in summary.fields[entry.key]?.items ?? const <ComicDisplayItem>[])
          if (item.text != null) item.text!,
  ];
}

class ComicField {
  const ComicField({required this.state, this.items = const [], this.reason});
  factory ComicField.fromJson(Map data) {
    final state = data['state'];
    if (state == 'unavailable') {
      _keys(data, {'state', 'reason'});
      if (!{
        'notProvidedByEndpoint',
        'notRequested',
        'absentInResponse',
      }.contains(data['reason'])) {
        _invalid('Invalid unavailable reason');
      }
      return ComicField(state: state, reason: data['reason'] as String);
    }
    if (state == 'empty') {
      _keys(data, {'state'});
      return const ComicField(state: 'empty');
    }
    if (state != 'value') _invalid('Invalid comic field state');
    _keys(data, {'state', 'items'});
    final items = [
      for (final item in sourceList(data['items'], 'field.items'))
        ComicDisplayItem.fromJson(sourceObject(item, 'item')),
    ];
    if (items.isEmpty) _invalid('Value field requires items');
    return ComicField(state: 'value', items: List.unmodifiable(items));
  }
  final String state;
  final String? reason;
  final List<ComicDisplayItem> items;
  Map<String, Object?> toJson() => {
    'state': state,
    if (reason != null) 'reason': reason,
    if (state == 'value') 'items': [for (final item in items) item.toJson()],
  };
}

class ComicDisplayItem {
  const ComicDisplayItem({
    this.text,
    this.query,
    this.target,
    this.translation,
    this.rating,
  });
  factory ComicDisplayItem.fromJson(Map data) {
    if (data.containsKey('value')) {
      _keys(data, {'value', 'max', 'count'});
      return ComicDisplayItem(rating: ComicRating.fromJson(data));
    }
    _keys(data, {'text', 'query', 'target', 'translation'});
    final text = sourceString(data['text'], 'item.text');
    String? query;
    Map<String, Object?>? target;
    TagTranslationIdentity? translation;
    if (data.containsKey('query')) {
      query = sourceString(data['query'], 'item.query');
    }
    if (data.containsKey('target')) {
      target = sourceObject(data['target'], 'item.target');
      validateSourceJson(target);
      target = Map.unmodifiable(target);
    }
    if (query != null && target != null) _invalid('Conflicting navigation');
    if (data.containsKey('translation')) {
      final raw = sourceObject(data['translation'], 'translation');
      _keys(raw, {'namespace', 'name'});
      translation = TagTranslationIdentity(
        namespace: sourceString(raw['namespace'], 'namespace'),
        name: sourceString(raw['name'], 'name'),
      );
    }
    return ComicDisplayItem(
      text: text,
      query: query,
      target: target,
      translation: translation,
    );
  }
  final String? text, query;
  final Map<String, Object?>? target;
  final TagTranslationIdentity? translation;
  final ComicRating? rating;
  Map<String, Object?> toJson() =>
      rating?.toJson() ??
      {
        'text': text,
        if (query != null) 'query': query,
        if (target != null) 'target': target,
        if (translation != null) 'translation': translation!.toJson(),
      };
}

class ResolvedComicDisplayItem {
  const ResolvedComicDisplayItem(this.fieldId, this.field, this.item);
  final String fieldId;
  final SourceDisplayField field;
  final ComicDisplayItem item;
  String get label => field.label;
  String get type => field.type;
  String get action => field.action;
  String? get role => field.role;
  String? get text => item.text;
  String? get query => item.query;
  Map<String, Object?>? get target => item.target;
  TagTranslationIdentity? get translation => item.translation;
  ComicRating? get rating => item.rating;
  ComicTag toComicTag() => ComicTag(
    kind: role ?? 'content',
    name: text ?? '',
    group: label,
    translation: translation,
  );
}

typedef ComicDisplayEntry = ResolvedComicDisplayItem;
typedef ComicDisplayGroup = ResolvedComicDisplayField;

class ResolvedComicDisplayField {
  const ResolvedComicDisplayField(this.fieldId, this.field, this.items);
  final String fieldId;
  final SourceDisplayField field;
  final List<ResolvedComicDisplayItem> items;
  String get label => field.label;
  String get type => field.type;
  String get action => field.action;
}

class ComicProjection {
  ComicProjection.from(
    ComicSummary summary,
    SourceDisplay display, {
    String Function(ResolvedComicDisplayItem)? label,
  }) {
    _label = label ?? (item) => item.text ?? '';
    bool compatible(String id) {
      final field = summary.fields[id];
      final declaration = display.fields[id]!;
      if (field?.state != 'value') return false;
      return field!.items.every(
        (item) => declaration.type == 'rating'
            ? item.rating != null && field.items.length == 1
            : item.text != null &&
                  item.rating == null &&
                  switch (declaration.action) {
                    'search' => item.query != null && item.target == null,
                    'list' => item.target != null && item.query == null,
                    _ => item.query == null && item.target == null,
                  },
      );
    }

    List<ResolvedComicDisplayItem> resolve(List<String> ids) =>
        List.unmodifiable([
          for (final id in ids)
            if (compatible(id))
              for (final item in summary.fields[id]!.items)
                ResolvedComicDisplayItem(id, display.fields[id]!, item),
        ]);
    subtitleItems = resolve(display.list.subtitle);
    tags = resolve(display.list.tags);
    statsItems = resolve(display.list.stats);
    badgeItems = resolve(display.list.badge);
    ratingItems = resolve(display.list.rating);
    detail = List.unmodifiable([
      for (final id in display.detail)
        if (resolve([id]).isNotEmpty)
          ResolvedComicDisplayField(id, display.fields[id]!, resolve([id])),
    ]);
  }
  late final List<ResolvedComicDisplayItem> subtitleItems,
      tags,
      statsItems,
      badgeItems,
      ratingItems;
  late final List<ResolvedComicDisplayField> detail;
  late final String Function(ResolvedComicDisplayItem) _label;
  String? get subtitle =>
      subtitleItems.isEmpty ? null : subtitleItems.map(_label).join(' / ');
  String? get stats =>
      statsItems.isEmpty ? null : statsItems.map(_label).join(' · ');
  String? get badge =>
      badgeItems.isEmpty ? null : badgeItems.map(_label).join(' · ');
  ComicRating? get rating =>
      ratingItems.isEmpty ? null : ratingItems.first.rating;
}
