import 'dart:typed_data';

/// One chapter in logical reading order, independent of its storage or source.
///
/// [pageCount] must be positive and stable for this instance. [readPage] accepts
/// a zero-based index and returns encoded image bytes. Calls may be concurrent,
/// may fail asynchronously, and may be repeated to retry a failed page. The
/// implementation owns any source authentication, transport and temporary cache.
abstract interface class ReadingChapter {
  String get title;
  int get pageCount;
  Future<Uint8List> readPage(int index);
}
