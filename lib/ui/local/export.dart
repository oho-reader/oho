import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/export_files.dart';
import 'package:oho/ui/local/transfer_dialogs.dart';
import 'package:oho/ui/local/view_model.dart';
import 'package:share_plus/share_plus.dart';

Future<void> exportSelectedComics(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) async {
  final model = ref.read(localViewModelProvider.notifier);
  final subscription = ref.listenManual(localViewModelProvider, (_, _) {});
  var retained = false;
  try {
    final items = await model.exportSelection(ids);
    if (!context.mounted || items.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('导出 ${items.length} 部漫画'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Text(
              '${items.map((i) => '${i.title}：${i.chapterCount} 章').join('\n')}\n\n'
              '每部漫画生成一个 ZIP，包含作者、标签及来源信息。'
              '${items.any((i) => i.downloaded) ? '\n下载漫画仅包含本机已完成的全部章节，可能不是完整作品；不会联网补全，也不包含未完成下载。' : ''}'
              '\n即使只选中某个下载章节，也会导出该漫画的全部已完成章节。',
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
    final results = await runLocalOperation(context, () => model.export(items));
    final files = results
        .where((r) => r.file != null)
        .map((r) => r.file!)
        .toList();
    if (!context.mounted) return;
    if (files.isNotEmpty) {
      final share = await showDialog<bool>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text('已生成 ${files.length} 个漫画包'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('保存到文件'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('系统分享'),
            ),
          ],
        ),
      );
      if (share == false && context.mounted) {
        await runLocalOperation(
          context,
          () => ExportFiles.save(files),
          cancellable: false,
          label: '正在保存漫画文件…',
        );
      } else if (share == true && context.mounted) {
        final box = context.findRenderObject() as RenderBox?;
        final origin = box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size;
        retained = true;
        await model.finishExport(retainForSharing: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [for (final file in files) XFile(file.path)],
            sharePositionOrigin: origin,
          ),
        );
      }
    }
    if (context.mounted) {
      await showTransferResults(context, [
        for (final result in results)
          '${result.item.title}：${result.error ?? '漫画包生成成功'}',
        if (results.length < items.length) '已取消：其余漫画未处理',
      ]);
    }
  } finally {
    try {
      await model.finishExport(retainForSharing: retained);
    } finally {
      subscription.close();
    }
  }
}
