import 'package:oho/domain/comic.dart';

/// A source-provided comic list page with an explicit addressing mode.
class ComicPage {
  ComicPage({
    required Iterable<ComicSummary> items,
    this.totalPages,
    this.nextCursor,
    this.prevCursor,
    this.position,
    this.seek,
    this.pagination = 'page',
    this.singlePage = false,
  }) : items = List.unmodifiable(items);

  factory ComicPage.fromJson(
    String sourceId,
    Map data, {
    String pagination = 'page',
    bool allowSinglePage = true,
  }) => ComicPage(
    items: [
      for (final item in data['items'] as List)
        ComicSummary.fromJson(sourceId, item as Map),
    ],
    totalPages: pagination == 'page' ? data['totalPages'] as int? : null,
    nextCursor: pagination == 'cursor' ? data['nextCursor'] as String? : null,
    prevCursor: pagination == 'cursor' ? data['prevCursor'] as String? : null,
    position: pagination == 'cursor' ? data['position'] as String? : null,
    seek: pagination == 'cursor' && data['seek'] != null
        ? ComicSeekCapabilities.fromJson(data['seek'] as Map)
        : null,
    pagination: pagination,
    singlePage: allowSinglePage && data['singlePage'] == true,
  );

  final List<ComicSummary> items;
  final int? totalPages;
  final String? nextCursor;
  final String? prevCursor;
  final String? position;
  final ComicSeekCapabilities? seek;
  final String pagination;
  final bool singlePage;
}

/// Session storage is independent of the currently visible navigation sequence.
class ComicCursorCache {
  bool refreshHead = false;
  final requests = <String, ComicPage>{};
  final positions = <String, ComicPage>{};
}

/// Sparse cached pages keyed by zero-based index, including the requested index
/// when loading or showing an error. Missing pages are never fetched implicitly.
class ComicPaginationState {
  const ComicPaginationState({
    this.pages = const {},
    this.index = 0,
    this.totalPages,
    this.loading = false,
    this.error,
    this.generation = 0,
    this.pagination = 'page',
    this.singlePage = false,
  });

  final Map<int, ComicPage> pages;
  final int index;
  final int? totalPages;
  final bool loading;
  final String? error;
  final int generation;
  final String pagination;
  final bool singlePage;
  bool get isCursor => pagination == 'cursor';
  ComicPage? get current => pages[index];
  bool get canPrevious =>
      !singlePage &&
      !loading &&
      (index > 0 || (isCursor && current?.prevCursor != null));
  bool get canNext =>
      !singlePage &&
      !loading &&
      (isCursor
          ? current != null && current!.nextCursor != null
          : (current != null || error != null) &&
                (totalPages == null || index + 1 < totalPages!));
}

/// Source-declared list positioning. Tokens and direction IDs are opaque to UI.
class ComicSeekType {
  ComicSeekType(Map data)
    : kind = data['kind'] as String,
      label = data['label'] as String?,
      format = data['format'] as String?,
      units = List<String>.unmodifiable(data['units'] as List? ?? []),
      directions = List<String>.unmodifiable(data['directions'] as List);

  final String kind;
  final String? label;
  final String? format;
  final List<String> units;
  final List<String> directions;
}

class ComicSeekCapabilities {
  ComicSeekCapabilities._(this.types, this.directions);

  factory ComicSeekCapabilities.fromJson(Map data) {
    Never invalid() =>
        throw const FormatException('Invalid list seek capabilities');
    final rawDirections = data['directions'];
    final rawTypes = data['types'];
    if (rawDirections is! List ||
        rawDirections.isEmpty ||
        rawTypes is! List ||
        rawTypes.isEmpty) {
      invalid();
    }
    final directions = <String, String>{};
    for (final raw in rawDirections) {
      if (raw is! Map) invalid();
      final id = raw['id'];
      final label = raw['label'];
      if (id is! String ||
          id.trim().isEmpty ||
          label is! String ||
          label.trim().isEmpty ||
          directions.containsKey(id)) {
        invalid();
      }
      directions[id] = label;
    }
    final types = <ComicSeekType>[];
    final kinds = <String>{};
    for (final raw in rawTypes) {
      if (raw is! Map ||
          !{'timeOffset', 'date', 'identifier'}.contains(raw['kind']) ||
          !kinds.add(raw['kind'] as String)) {
        invalid();
      }
      final selected = raw['directions'];
      if (selected is! List ||
          selected.isEmpty ||
          selected.toSet().length != selected.length ||
          selected.any((id) => !directions.containsKey(id))) {
        invalid();
      }
      if (raw['label'] != null &&
          (raw['label'] is! String ||
              (raw['label'] as String).trim().isEmpty)) {
        invalid();
      }
      if (raw['kind'] == 'timeOffset') {
        final units = raw['units'];
        if (units is! List ||
            units.isEmpty ||
            units.toSet().length != units.length ||
            units.any(
              (unit) => !{'day', 'week', 'month', 'year'}.contains(unit),
            )) {
          invalid();
        }
      } else if (raw.containsKey('units')) {
        invalid();
      }
      if (raw['format'] != null &&
          (raw['kind'] != 'identifier' || raw['format'] != 'digits')) {
        invalid();
      }
      types.add(ComicSeekType(raw));
    }
    return ComicSeekCapabilities._(
      List.unmodifiable(types),
      Map.unmodifiable(directions),
    );
  }

  final List<ComicSeekType> types;
  final Map<String, String> directions;

  bool allows(ComicSeekRequest request) => types.any(
    (type) =>
        type.kind == request.kind &&
        type.directions.contains(request.direction) &&
        (type.kind != 'timeOffset' || type.units.contains(request.unit)) &&
        (type.format != 'digits' ||
            RegExp(r'^[0-9]+$').hasMatch(request.value as String)),
  );
}

class ComicSeekRequest {
  ComicSeekRequest({
    required this.anchor,
    required this.kind,
    required this.value,
    required this.direction,
    this.unit,
  }) {
    if (anchor.trim().isEmpty ||
        direction.trim().isEmpty ||
        !{'timeOffset', 'date', 'identifier'}.contains(kind)) {
      throw const FormatException('Invalid list seek request');
    }
    if (kind == 'timeOffset') {
      if (value is! int ||
          (value as int) < 1 ||
          !{'day', 'week', 'month', 'year'}.contains(unit)) {
        throw const FormatException('Invalid time offset');
      }
    } else {
      if (unit != null ||
          value is! String ||
          (value as String).trim().isEmpty) {
        throw const FormatException('Invalid seek value');
      }
      if (kind == 'date') {
        final date = DateTime.tryParse(value as String);
        if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value as String) ||
            date == null ||
            date.toIso8601String().substring(0, 10) != value) {
          throw const FormatException('Invalid seek date');
        }
      }
    }
  }

  factory ComicSeekRequest.fromJson(Map data) => ComicSeekRequest(
    anchor: data['anchor'] as String,
    kind: data['kind'] as String,
    value: data['value'] as Object,
    direction: data['direction'] as String,
    unit: data['unit'] as String?,
  );

  final String anchor;
  final String kind;
  final Object value;
  final String direction;
  final String? unit;

  Map<String, Object?> toJson() => {
    'anchor': anchor,
    'kind': kind,
    'value': value,
    'direction': direction,
    if (unit != null) 'unit': unit,
  };
}
