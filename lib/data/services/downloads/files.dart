import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/download.dart';

/// Rejects HTTP error bodies and broken images before a page is checkpointed.
Future<void> validateDownloadedImage(Uint8List bytes) async {
  final image = await decodeComicImage(bytes);
  image.dispose();
}

/// Private checkpoints and published page bytes. Queue state stays in the repository.
class DownloadFiles {
  DownloadFiles(this.directory);
  final Directory directory;

  Directory folder(String id) => Directory(p.join(directory.path, id));
  File _page(String id, int index) =>
      File(p.join(folder(id).path, '$index.page'));
  Future<Uint8List> read(String id, int index) =>
      _page(id, index).readAsBytes();

  ChapterContent chapter(ChapterDownloadInfo content) =>
      _DownloadedChapter(this, content);

  Future<void> remove(String id) async {
    final target = folder(id);
    if (await target.exists()) await target.delete(recursive: true);
  }

  Future<int> count(String id, int pageCount) async {
    var count = 0;
    for (var i = 0; i < pageCount; i++) {
      final file = _page(id, i);
      if (await file.exists() && await file.length() > 0) count++;
    }
    return count;
  }

  Future<void> create() => directory.create(recursive: true);
  Future<void> createChapter(String id) => folder(id).create(recursive: true);

  /// Run after restoring queue records; preserves the original cleanup order.
  Future<void> retain(Set<String> ids) async {
    await for (final entry in directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      } else if (entry is Directory) {
        await for (final file in entry.list(followLinks: false)) {
          if (file.path.endsWith('.pending')) await file.delete();
        }
      }
    }
  }

  /// The caller validates bytes and serializes the revision check with this commit.
  Future<void> checkpoint(String id, int index, Uint8List bytes) async {
    final target = _page(id, index);
    final temporary = File('${target.path}.pending');
    await temporary.writeAsBytes(bytes, flush: true);
    if (await target.exists()) await target.delete();
    await temporary.rename(target.path);
  }
}

class _DownloadedChapter implements ChapterContent {
  _DownloadedChapter(this._files, this._content);
  final DownloadFiles _files;
  final ChapterDownloadInfo _content;
  @override
  String get title => _content.chapter.title;
  @override
  int get pageCount => _content.pageCount;
  @override
  Future<Uint8List> readPage(int index) {
    RangeError.checkValueInInterval(index, 0, pageCount - 1);
    return _files.read(_content.id, index);
  }
}
