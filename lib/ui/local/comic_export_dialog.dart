import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_export_coordinator.dart';
import 'package:oho/data/services/export_files.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/local/local_view_model.dart';

Future<void> exportSelectedComics(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids, {
  List<ComicExportItem>? selection,
}) async {
  final model = ref.read(localViewModelProvider.notifier);
  final log = ref.read(appLogProvider);
  final subscription = ref.listenManual(localViewModelProvider, (_, _) {});
  ExportFiles? destination;
  var items = <ComicExportItem>[];
  void notify(String message) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  try {
    items = selection ?? await model.exportSelection(ids);
    if (!context.mounted || items.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('导出 ${items.length} 部漫画'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Text(
              items.map((i) => '${i.title}：${i.chapterCount} 章').join('\n'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    destination = await ExportFiles.pickDirectory();
    if (destination == null || !context.mounted) return;
    final result = await model.export(items, destination);
    notify(
      result.failed.isEmpty
          ? '已导出 ${result.saved} 部漫画'
          : '已导出 ${result.saved} 部，失败 ${result.failed.length} 部\n'
                '${result.failed.join('、')}\n详细原因请查看日志',
    );
  } catch (error, stack) {
    log.record(
      LogLevel.error,
      'comic_export',
      'export_failed',
      error: error,
      stack: stack,
    );
    notify(
      '导出失败${items.isEmpty ? '' : '：${items.map((item) => item.title).join('、')}'}'
      '\n详细原因请查看日志',
    );
  } finally {
    try {
      await destination?.close();
    } catch (error, stack) {
      log.record(
        LogLevel.warning,
        'comic_export',
        'release_failed',
        error: error,
        stack: stack,
      );
    } finally {
      subscription.close();
    }
  }
}
