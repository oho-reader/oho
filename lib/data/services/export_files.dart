import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Owns access to a chosen export directory until [close] is called.
class ExportFiles {
  ExportFiles._(this._directory, this._native);
  static const _channel = MethodChannel('oho/export_files');
  final String _directory;
  final bool _native;

  static Future<ExportFiles?> pickDirectory() async {
    final native =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final directory = native
        ? await _channel.invokeMethod<String>('pick')
        : await FilePicker.getDirectoryPath(dialogTitle: '选择漫画导出目录');
    return directory == null ? null : ExportFiles._(directory, native);
  }

  /// Copies one package without collecting the file into memory.
  Future<void> save(File file) async {
    if (_native) {
      await _channel.invokeMethod<void>('save', {
        'directory': _directory,
        'path': file.path,
      });
      return;
    }
    final target = File(p.join(_directory, p.basename(file.path)));
    if (await target.exists()) {
      throw FileSystemException('目标文件已存在，不会覆盖', target.path);
    }
    try {
      await file.copy(target.path);
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  Future<void> close() async {
    if (_native) await _channel.invokeMethod<void>('release', _directory);
  }
}
