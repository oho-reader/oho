import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/import/archive.dart';

import '../../support/local_archive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 保留理由：不可信压缩包的路径穿越可能覆盖用户文件，必须在解压前拒绝。
  // 成本：三个微型 ZIP，仅在临时目录操作，不加载格式兼容性夹具。
  test(
    'Unsafe archive paths cannot overwrite files outside the page directory',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'oho_unsafe_zip_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/source.cbz');
      final pages = await Directory('${directory.path}/pages').create();
      final sentinel = await File('${directory.path}/escape.jpg')
          .writeAsBytes([42]);
      for (final path in ['../escape.jpg', '/absolute.jpg', 'C:\\escape.jpg']) {
        await source.writeAsBytes(
          comicZip({
            path: [1],
          }),
        );
        await expectLater(
          ArchiveImporter.extract(source.path, pages.path),
          throwsFormatException,
        );
        expect(await sentinel.readAsBytes(), [42]);
        expect(await pages.list().toList(), isEmpty);
      }
    },
  );
}
