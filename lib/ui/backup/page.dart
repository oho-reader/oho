import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/backup.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/backup/view_model.dart';
import 'package:oho/ui/theme.dart';

class BackupPage extends StatelessWidget {
  const BackupPage({
    super.key,
    this.favoritesOnly = false,
    this.comicKeys,
    this.listIds,
  });
  final bool favoritesOnly;
  final Set<String>? comicKeys;
  final Set<int>? listIds;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(favoritesOnly ? '收藏导入导出' : '备份与恢复')),
    body: BackupContent(
      favoritesOnly: favoritesOnly,
      comicKeys: comicKeys,
      listIds: listIds,
    ),
  );
}

class BackupContent extends ConsumerStatefulWidget {
  const BackupContent({
    super.key,
    this.favoritesOnly = false,
    this.comicKeys,
    this.listIds,
    this.additionalActions = const [],
  });

  final bool favoritesOnly;
  final Set<String>? comicKeys;
  final Set<int>? listIds;
  final List<Widget> additionalActions;

  @override
  ConsumerState<BackupContent> createState() => _BackupContentState();
}

class _BackupContentState extends ConsumerState<BackupContent> {
  bool _selecting = false;
  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _export(BackupKind kind, {bool selected = false}) async {
    setState(() => _selecting = true);
    try {
      if (await showConfirmationDialog(
            context,
            title: kind == BackupKind.app ? '导出 App 数据' : '导出本地收藏',
            confirmLabel: '继续',
          ) !=
          true) {
        return;
      }
      if (!mounted) return;
      final bytes = await ref
          .read(backupViewModelProvider.notifier)
          .export(
            kind,
            comicKeys: selected ? widget.comicKeys : null,
            listIds: selected ? widget.listIds : null,
          );
      if (!mounted) return;
      final extension = kind == BackupKind.app ? 'ohobackup' : 'ohofavorites';
      final stamp = DateTime.now().toIso8601String().replaceAll(
        RegExp(r'[:.]'),
        '-',
      );
      final saved = await FilePicker.saveFile(
        fileName: 'oho-$stamp.$extension',
        bytes: bytes,
        mimeType: 'application/zip',
        dialogTitle: '保存备份',
      );
      if (saved != null) _message('备份已导出');
    } catch (error) {
      _message('导出失败：$error');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _import(BackupKind kind) async {
    final log = ref.read(appLogProvider);
    setState(() => _selecting = true);
    try {
      // System MIME filters do not recognize Oho's custom extensions.
      // Validate the archive contents and backup kind after selection instead.
      final file = await FilePicker.pickFile();
      if (file == null || !mounted) return;
      final backup = await ref
          .read(backupViewModelProvider.notifier)
          .inspect(file.readAsByteStream(), kind);
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('恢复备份'),
          content: Text(
            '备份时间：${backup.createdAt.toLocal()}\n'
            '收藏 ${backup.comics} 部，分组 ${backup.lists} 个\n'
            '${kind == BackupKind.app ? '历史 ${backup.history} 条，稍后再看 ${backup.readLater} 部，设置 ${backup.settings} 项' : ''}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('合并导入'),
            ),
            TextButton(
              style: destructiveButtonStyle(context),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('覆盖恢复…'),
            ),
          ],
        ),
      );
      if (replace == null || !mounted) return;
      if (replace &&
          await showConfirmationDialog(
                context,
                title: '确认覆盖恢复',
                confirmLabel: '继续',
                destructive: true,
              ) !=
              true) {
        return;
      }
      if (!mounted) return;
      final warning = await ref
          .read(backupViewModelProvider.notifier)
          .restore(backup, replace: replace);
      if (warning != null) {
        log.record(
          LogLevel.warning,
          'backup',
          'refresh_failed',
          message: warning,
        );
      }
      _message('导入成功');
    } catch (error, stack) {
      log.record(
        LogLevel.error,
        'backup',
        'import_failed',
        error: error,
        stack: stack,
      );
      _message('导入失败');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(backupViewModelProvider);
    final busy = _selecting || progress != null;
    return PopScope(
      canPop: !busy,
      child: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          if (progress != null)
            Padding(padding: const EdgeInsets.all(12), child: Text(progress)),
          Expanded(
            child: ListView(
              children: [
                if (!widget.favoritesOnly) ...[
                  ListTile(
                    title: const Text('导出 App 数据'),
                    leading: const Icon(Icons.backup_outlined),
                    onTap: busy ? null : () => _export(BackupKind.app),
                  ),
                  ListTile(
                    title: const Text('导入 App 数据'),
                    leading: const Icon(Icons.restore),
                    onTap: busy ? null : () => _import(BackupKind.app),
                  ),
                  const Divider(),
                ],
                ListTile(
                  title: const Text('导出全部本地收藏'),
                  leading: const Icon(Icons.file_upload_outlined),
                  onTap: busy ? null : () => _export(BackupKind.favorites),
                ),
                if (widget.comicKeys != null || widget.listIds != null)
                  ListTile(
                    title: Text(
                      widget.comicKeys != null
                          ? '导出所选 ${widget.comicKeys!.length} 部收藏'
                          : '导出当前收藏分组',
                    ),
                    leading: const Icon(Icons.checklist),
                    onTap: busy
                        ? null
                        : () => _export(BackupKind.favorites, selected: true),
                  ),
                ListTile(
                  title: const Text('导入本地收藏'),
                  leading: const Icon(Icons.file_download_outlined),
                  onTap: busy ? null : () => _import(BackupKind.favorites),
                ),
                ...widget.additionalActions,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
