import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// App-private, durable copies. Names never contain source-controlled paths.
class FavoriteImages {
  FavoriteImages({this.directory});
  final Directory? directory;
  Future<Directory> _root() async =>
      directory ??
      Directory(
        p.join(
          (await getApplicationSupportDirectory()).path,
          'image_favorites',
        ),
      );
  String _name(String key) => sha256.convert(utf8.encode(key)).toString();
  Future<File> _file(String key) async =>
      File(p.join((await _root()).path, _name(key)));

  Future<void> retain(Set<String> keys) async {
    final root = await _root();
    if (!await root.exists()) return;
    final retained = keys.map(_name).toSet();
    await for (final file in root.list(followLinks: false)) {
      if (file is File && !retained.contains(p.basename(file.path))) {
        await file.delete();
      }
    }
  }

  Future<Uint8List?> read(String key) async {
    final file = await _file(key);
    return await file.exists() ? file.readAsBytes() : null;
  }

  Future<void> save(String key, Uint8List bytes) async {
    final file = await _file(key);
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<void> remove(String key) async {
    final file = await _file(key);
    if (await file.exists()) await file.delete();
  }
}
