import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../models/comics/comics.dart';

/// Permanent, comic-owned cover files. No expiry, network fallback or body pages.
/// The bounded session copy preserves image identity across routes and tabs.
class DownloadCovers {
  DownloadCovers(this.directory);

  final Directory directory;
  static const _maxBytes = 32 * 1024 * 1024;
  static const _maxEntries = 128;
  final _memory = <String, Uint8List?>{};
  final _pending = <String, Future<Uint8List?>>{};
  int _bytes = 0;

  String _name(String key) => sha256.convert(utf8.encode(key)).toString();
  File _file(String key) => File(p.join(directory.path, _name(key)));

  Future<void> retain(Set<String> owners) async {
    await directory.create(recursive: true);
    final names = owners.map(_name).toSet();
    await for (final entry in directory.list(followLinks: false)) {
      if (!names.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
    for (final key in _memory.keys.toList()) {
      if (!owners.contains(key)) _remove(key);
    }
  }

  Future<bool> contains(ComicIdentity comic) => _file(comic.key).exists();

  Uint8List? cached(ComicIdentity comic) {
    if (!_memory.containsKey(comic.key)) return null;
    final bytes = _memory.remove(comic.key);
    _memory[comic.key] = bytes;
    return bytes;
  }

  Future<Uint8List?> read(ComicIdentity comic) {
    if (_memory.containsKey(comic.key)) return Future.value(cached(comic));
    return _pending.putIfAbsent(comic.key, () async {
      try {
        final bytes = await _file(comic.key).readAsBytes();
        final result = bytes.isEmpty ? null : bytes;
        _remember(comic.key, result);
        return result;
      } on FileSystemException {
        // Missing local artwork is unavailable, never a reason to go online.
        _remember(comic.key, null);
        return null;
      } finally {
        _pending.remove(comic.key);
      }
    });
  }

  /// An empty file records that the source does not provide a cover.
  Future<void> save(ComicIdentity comic, Uint8List? bytes) async {
    // Settle an older disk read before publishing the replacement in memory.
    await _pending[comic.key];
    await directory.create(recursive: true);
    final target = _file(comic.key);
    final temporary = File('${target.path}.pending');
    await temporary.writeAsBytes(bytes ?? const [], flush: true);
    await temporary.rename(target.path);
    _remember(comic.key, bytes);
  }

  void _remove(String key) {
    _bytes -= _memory.remove(key)?.length ?? 0;
  }

  void _remember(String key, Uint8List? bytes) {
    _remove(key);
    if (bytes != null && bytes.length > _maxBytes) return;
    _memory[key] = bytes;
    _bytes += bytes?.length ?? 0;
    while (_bytes > _maxBytes || _memory.length > _maxEntries) {
      _remove(_memory.keys.first);
    }
  }
}
