import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:oho/domain/comic.dart';
import 'package:path/path.dart' as p;

/// Permanent, comic-owned cover files. No expiry, network fallback or body pages.
class DownloadCovers {
  DownloadCovers(this.directory);

  final Directory directory;
  final _pending = <String, Future<Uint8List?>>{};
  final _versions = <String, int>{};

  String _name(String key) => sha256.convert(utf8.encode(key)).toString();
  File _file(String key) => File(p.join(directory.path, _name(key)));

  int version(ComicIdentity comic) => _versions[comic.key] ?? 0;

  Future<void> retain(Set<String> owners) async {
    await directory.create(recursive: true);
    final names = owners.map(_name).toSet();
    await for (final entry in directory.list(followLinks: false)) {
      if (!names.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
    _versions.removeWhere((key, _) => !owners.contains(key));
  }

  Future<bool> contains(ComicIdentity comic) => _file(comic.key).exists();

  Future<Uint8List?> read(ComicIdentity comic) {
    return _pending.putIfAbsent(comic.key, () async {
      try {
        final bytes = await _file(comic.key).readAsBytes();
        return bytes.isEmpty ? null : bytes;
      } on FileSystemException {
        // Missing local artwork is unavailable, never a reason to go online.
        return null;
      } finally {
        _pending.remove(comic.key);
      }
    });
  }

  /// An empty file records that the source does not provide a cover.
  Future<void> save(ComicIdentity comic, Uint8List? bytes) async {
    // Settle an older disk read before publishing the replacement.
    await _pending[comic.key];
    await directory.create(recursive: true);
    final target = _file(comic.key);
    final temporary = File('${target.path}.pending');
    await temporary.writeAsBytes(bytes ?? const [], flush: true);
    await temporary.rename(target.path);
    _versions[comic.key] = (_versions[comic.key] ?? 0) + 1;
  }
}
