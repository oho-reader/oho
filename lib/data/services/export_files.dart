import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Exports existing files without collecting whole comics into memory.
class ExportFiles {
  static const _channel = MethodChannel('oho/export_files');

  static Future<bool> save(List<File> files) async {
    if (files.isEmpty) return false;
    if (Platform.isAndroid || Platform.isIOS) {
      return await _channel.invokeMethod<bool>(
            'save',
            files.map((f) => f.path).toList(),
          ) ??
          false;
    }
    final destination = await FilePicker.getDirectoryPath(
      dialogTitle: '选择漫画导出目录',
    );
    if (destination == null) return false;
    for (final file in files) {
      final target = File(p.join(destination, p.basename(file.path)));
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
    return true;
  }
}
