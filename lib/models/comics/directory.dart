import '../sources/api.dart';
import 'comics.dart';

/// Validates complete pages before atomically advancing directory state.
class ComicDirectoryModel {
  final List<ComicChapter> _items = [];
  final Set<String> _cursors = {};
  String? _cursor;
  bool _complete = false;
  List<ComicChapter> get items => List.unmodifiable(_items);
  String? get cursor => _cursor;
  bool get complete => _complete;

  void append(Map page) {
    final incoming = [
      for (final value in page['items'] as List)
        ComicChapter.fromJson(value as Map),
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
}
