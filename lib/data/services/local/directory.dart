import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// An import-only handle. Android entries retain SAF URIs, never guessed paths.
class ImportEntry {
  const ImportEntry(
    this.path,
    this.name, {
    required this.isDirectory,
    this._saf = false,
  });

  factory ImportEntry.directory(String path) => ImportEntry(
    path,
    p.basename(p.normalize(Directory(path).absolute.path)),
    isDirectory: true,
  );

  static const _channel = MethodChannel('oho/import_directory');
  final String path;
  final String name;
  final bool isDirectory;
  final bool _saf;

  static ImportEntry _fromMap(Map data, {required bool saf}) => ImportEntry(
    data['path'] as String,
    data['name'] as String,
    isDirectory: data['directory'] as bool,
    saf: saf,
  );

  Future<List<ImportEntry>> children() async {
    if (_saf) {
      final values = await _channel.invokeListMethod<Map>('list', path);
      return values!.map((value) => _fromMap(value, saf: true)).toList();
    }
    return [
      await for (final entry in Directory(path).list(followLinks: false))
        if (entry is File || entry is Directory)
          ImportEntry(
            entry.path,
            p.basename(entry.path),
            isDirectory: entry is Directory,
          ),
    ];
  }

  /// Copies a selected entry once into caller-owned staging. Archive-backed
  /// entries override this to decode directly to the destination in a worker.
  Future<int> writeTo(
    String destination, {
    required int maxBytes,
    void Function()? checkCancellation,
  }) async {
    checkCancellation?.call();
    final output = await File(destination).open(mode: FileMode.write);
    var count = 0;
    try {
      await for (final chunk in openRead()) {
        checkCancellation?.call();
        if (chunk.length > maxBytes - count) {
          throw const FormatException('文件超过大小限制');
        }
        await output.writeFrom(chunk);
        count += chunk.length;
      }
      if (count == 0) throw const FormatException('文件为空');
      await output.flush();
      checkCancellation?.call();
      return count;
    } finally {
      await output.close();
    }
  }

  Stream<List<int>> openRead() async* {
    if (!_saf) {
      yield* File(path).openRead();
      return;
    }
    final token = await _channel.invokeMethod<int>('open', path);
    try {
      while (true) {
        final bytes = await _channel.invokeMethod<Uint8List>('read', token);
        if (bytes == null || bytes.isEmpty) break;
        yield bytes;
      }
    } finally {
      await _channel.invokeMethod<void>('close', token);
    }
  }
}

/// Keeps iOS security-scoped access alive until the import finishes.
class ImportDirectorySelection {
  ImportDirectorySelection._(this.root, this._native);
  final ImportEntry root;
  final bool _native;

  static Future<ImportDirectorySelection?> pick() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final value = await ImportEntry._channel.invokeMapMethod<String, Object?>(
        'pick',
      );
      return value == null
          ? null
          : ImportDirectorySelection._(
              ImportEntry._fromMap(value, saf: Platform.isAndroid),
              true,
            );
    }
    final path = await FilePicker.getDirectoryPath();
    return path == null
        ? null
        : ImportDirectorySelection._(ImportEntry.directory(path), false);
  }

  Future<void> close() async {
    if (_native) await ImportEntry._channel.invokeMethod<void>('release');
  }
}
