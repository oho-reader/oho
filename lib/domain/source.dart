import 'dart:convert';

import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_constraints.dart';

class CategoryEntry {
  CategoryEntry(this.source, this.title, Map target)
    : target = Map<String, Object?>.unmodifiable(target);
  final CategorySource source;
  final String title;
  final Map<String, Object?> target;
}

class CategoryGroup {
  const CategoryGroup(this.title, this.items);
  final String title;
  final List<CategoryEntry> items;
}

class ExploreSection {
  ExploreSection(String sourceId, Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      comics = [
        for (final value in data['comics'] as List)
          ComicSummary.fromJson(sourceId, value as Map),
      ],
      more = data['more'] == null
          ? null
          : Map<String, Object?>.unmodifiable(data['more'] as Map);
  final String id;
  final String title;
  final List<ComicSummary> comics;
  final Map<String, Object?>? more;
}

class InstalledSource {
  const InstalledSource(
    this.manifest, {
    required this.enabled,
    this.error,
    this.repositoryUrl,
  });
  final SourceManifest manifest;
  final bool enabled;
  final String? error;
  final String? repositoryUrl;
}

/// A searchable source and its installation identity.
class SearchSource {
  const SearchSource(
    this.id,
    this.name,
    this.revision, {
    this.filters = const [],
    this.pagination = 'page',
    this.dynamicFilters = false,
  });
  final String id;
  final String name;
  final String revision;
  final List<SearchFilter> filters;
  final String pagination;
  final bool dynamicFilters;
}

/// Drop removed options and apply defaults after a target's declarations load.
Map<String, Object?> sourceFilterValues(
  List<SearchFilter> groups,
  Map<String, Object?> choices,
) => {for (final group in groups) group.key: ?group.choice(choices[group.key])};

/// One source-defined dropdown or multi-select filter group.
class SearchFilter {
  SearchFilter(Map<String, Object?> declaration)
    : key = declaration['key'] as String,
      label = declaration['label'] as String,
      defaultValue = declaration['default'],
      multiple = declaration['type'] == 'multiselect',
      enabled = declaration['enabled'] != false,
      options = Map.unmodifiable({
        for (final option in declaration['options'] as List)
          (option as Map)['value'] as String: option['label'] as String,
      }) {
    validateSourceFilters([declaration]);
  }
  final String key;
  final String label;
  final Object? defaultValue;
  final bool multiple;
  bool accepts(Object? value) => multiple
      ? value is List &&
            value.every((v) => v is String && options.containsKey(v)) &&
            value.toSet().length == value.length
      : value is String && options.containsKey(value);
  Object? choice(Object? value) => accepts(value)
      ? (value is List
            ? List<String>.unmodifiable(value.cast<String>())
            : value)
      : defaultValue is List
      ? List<String>.unmodifiable((defaultValue as List).cast<String>())
      : defaultValue ?? (multiple ? const <String>[] : null);
  final bool enabled;
  final Map<String, String> options;
}

/// An enabled source shown in Category, including sources without categories.
class CategorySource {
  const CategorySource(
    this.id,
    this.name,
    this.revision, {
    this.filters = const [],
    this.pagination = 'page',
  });
  final String id;
  final String name;
  final String revision;
  final List<SearchFilter> filters;
  final String pagination;
}

class SourceExplore {
  SourceExplore(
    this.manifest,
    Map<String, Object?> declaration,
    this.revision, {
    List<SearchFilter> filters = const [],
    this.hasHome = false,
    this.pagination = 'page',
  }) : _declaration = Map.unmodifiable(declaration),
       _commonFilters = filters;
  final List<SearchFilter> _commonFilters;
  final bool hasHome;
  final String pagination;
  List<SearchFilter> get filterGroups => _declaration.containsKey('filters')
      ? [
          for (final filter in _declaration['filters'] as List)
            if ({'dropdown', 'multiselect'}.contains((filter as Map)['type']))
              SearchFilter(Map<String, Object?>.from(filter)),
        ]
      : _commonFilters;
  final SourceManifest manifest;
  final Map<String, Object?> _declaration;
  final String revision;
  String get sourceId => manifest.id;
  String get id => _declaration['id'] as String;
  String get key => jsonEncode([sourceId, id]);
  String get title => _declaration['title'] as String;
  String get label => '${manifest.name} · $title';
  Map<String, Object?> get target =>
      Map<String, Object?>.from(_declaration['target'] as Map);
  Map<String, Object?> get filters => {
    for (final filter in (_declaration['filters'] as List? ?? const []))
      if ((filter as Map)['default'] != null)
        filter['key'] as String: filter['default'],
  };
}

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

/// HTTP failure while fetching image bytes, with status preserved for recovery.
class ImageHttpException extends SourceException {
  ImageHttpException(this.status)
    : super(
        status >= 500 && status <= 599 ? 'imageServerError' : 'requestFailed',
        'Image HTTP $status',
      );
  final int status;
}

class SourceManifest {
  const SourceManifest(this.json);
  static const apiVersion = 1;
  static const maxScriptBytes = 2 * 1024 * 1024;
  final Map<String, Object?> json;
  String get id => json['id']! as String;
  String get name => json['name']! as String;
  String get version => json['version']! as String;
  int get apiVersionValue => json['apiVersion']! as int;
  String? get description => json['description'] as String?;
  String? get author => json['author'] as String?;
}
