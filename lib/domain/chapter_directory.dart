import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/source.dart';

/// A transient, ascending directory. Concurrent consumers share each request.
/// Invalid cursor/order/identity data fails without corrupting loaded pages.
class ChapterDirectory {
  ChapterDirectory(this._fetch);
  ChapterDirectory.fromItems(List<ChapterInfo> items)
    : _fetch = ((_) async => throw StateError('Directory is complete')) {
    _append({
      'items': [for (final item in items) item.toJson()],
      'nextCursor': null,
    });
  }
  final Future<Map> Function(String? cursor) _fetch;
  Future<void>? _pending;
  final List<ChapterInfo> _items = [];
  final Set<String> _cursors = {};
  String? _cursor;
  bool _complete = false;
  List<ChapterInfo> get items => List.unmodifiable(_items);
  bool get complete => _complete;

  void _append(Map page) {
    final incoming = [
      for (final value in page['items'] as List)
        ChapterInfo.fromJson(value as Map),
    ];
    final ids = _items.map((item) => item.id).toSet();
    num? lastOrder = _items.lastOrNull?.order;
    for (final chapter in incoming) {
      if (!ids.add(chapter.id) ||
          !chapter.order.isFinite ||
          (lastOrder != null && chapter.order < lastOrder)) {
        throw const SourceException('invalidData', '章节必须按 order 升序且 ID 唯一');
      }
      lastOrder = chapter.order;
    }
    final next = page['nextCursor'] as String?;
    if (next != null &&
        (next == _cursor || _cursors.contains(next) || incoming.isEmpty)) {
      throw const SourceException('invalidData', '章节分页游标未前进');
    }
    if (_cursor != null) _cursors.add(_cursor!);
    _items.addAll(incoming);
    _cursor = next;
    _complete = next == null;
  }

  Map<String?, String> get groups => {
    for (final chapter in items) chapter.groupId: chapter.group ?? '默认',
  };
  bool get hasGroups => items.any((chapter) => chapter.groupId != null);
  List<ChapterInfo> groupItems(String? id) =>
      items.where((chapter) => chapter.groupId == id).toList();

  Future<void> loadNext() {
    if (_complete) return Future.value();
    return _pending ??= _load().whenComplete(() => _pending = null);
  }

  Future<void> _load() async {
    _append(await _fetch(_cursor));
  }

  Future<void> loadAll() async {
    while (!complete) {
      await loadNext();
    }
  }

  Future<String> first() async {
    if (_items.isEmpty && !complete) await loadNext();
    if (_items.isEmpty) throw const SourceException('notFound', '暂无章节');
    return _items.first.id;
  }

  Future<int> _find(String id) async {
    while (true) {
      final index = _items.indexWhere((chapter) => chapter.id == id);
      if (index >= 0) return index;
      if (complete) throw const SourceException('notFound', '历史章节已失效，请重新选择章节');
      await loadNext();
    }
  }

  Future<void> requireChapter(String id) async {
    await _find(id);
  }

  /// Loads only enough of the ascending directory to locate the chapter and
  /// distinguish a single chapter from a multi-chapter comic.
  Future<({int number, bool hasMultipleChapters})> chapterPosition(
    String id,
  ) async {
    final index = await _find(id);
    while (_items.length < 2 && !complete) {
      await loadNext();
    }
    return (number: index + 1, hasMultipleChapters: _items.length > 1);
  }

  Future<String?> adjacent(String id, int direction) async {
    final index = await _find(id);
    final target = index + direction;
    if (target < 0) return null;
    while (target >= _items.length && !complete) {
      await loadNext();
    }
    return target < _items.length ? _items[target].id : null;
  }
}
