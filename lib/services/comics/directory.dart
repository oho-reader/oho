import '../../models/comics/comics.dart';
import '../../models/comics/directory.dart';
import '../../models/sources/api.dart';

/// A transient, ascending directory. Concurrent consumers share each request.
/// Invalid cursor/order/identity data fails without corrupting loaded pages.
class ComicDirectoryService {
  ComicDirectoryService(this._fetch, {ComicDirectoryModel? model})
    : model = model ?? ComicDirectoryModel();
  final ComicDirectoryModel model;
  final Future<Map> Function(String? cursor) _fetch;
  List<ComicChapter> get _items => model.items;
  bool get _complete => model.complete;
  Future<void>? _pending;
  List<ComicChapter> get items => model.items;
  bool get complete => model.complete;

  Map<String?, String> get groups => {
    for (final chapter in items) chapter.groupId: chapter.group ?? '默认',
  };
  bool get hasGroups => items.any((chapter) => chapter.groupId != null);
  List<ComicChapter> groupItems(String? id) =>
      items.where((chapter) => chapter.groupId == id).toList();

  Future<void> loadNext() {
    if (_complete) return Future.value();
    return _pending ??= _load().whenComplete(() => _pending = null);
  }

  Future<void> _load() async {
    model.append(await _fetch(model.cursor));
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
