import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/backup/backup_view_model.dart';
import 'package:oho/ui/app_theme.dart';

class _BackupPasswordDialog extends StatefulWidget {
  const _BackupPasswordDialog({required this.create});
  final bool create;
  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _form = GlobalKey<FormState>();
  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _password.text);
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.create ? '设置备份密码' : '输入备份密码'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: '密码'),
            validator: (value) => value == null || value.isEmpty
                ? '请输入密码'
                : widget.create && (value.length < 8 || value.length > 1024)
                ? '密码需为 8 至 1024 个字符'
                : null,
            onFieldSubmitted: widget.create ? null : (_) => _submit(),
          ),
          if (widget.create) ...[
            TextFormField(
              controller: _confirmation,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: '确认密码'),
              validator: (value) => value != _password.text ? '两次输入不一致' : null,
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            const Text('密码遗失后无法恢复此备份。'),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('确定')),
    ],
  );
}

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

  Future<String?> _password({bool create = false}) {
    if (!mounted) return Future.value();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BackupPasswordDialog(create: create),
    );
  }

  Future<void> _export(BackupKind kind, {bool selected = false}) {
    final log = ref.read(appLogProvider);
    return log.inOperation(
      log.newOperation(),
      () => _performExport(kind, selected: selected),
    );
  }

  Future<void> _performExport(BackupKind kind, {bool selected = false}) async {
    setState(() => _selecting = true);
    try {
      final password = kind == BackupKind.app
          ? await _password(create: true)
          : null;
      if (kind == BackupKind.app && password == null) return;
      final bytes = await ref
          .read(backupViewModelProvider.notifier)
          .export(
            kind,
            comicKeys: selected ? widget.comicKeys : null,
            listIds: selected ? widget.listIds : null,
            password: password,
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
        mimeType: kind == BackupKind.app
            ? 'application/octet-stream'
            : 'application/zip',
        dialogTitle: '保存备份',
      );
      ref
          .read(appLogProvider)
          .record(
            LogLevel.info,
            'backup',
            saved == null ? 'export_cancelled' : 'export_completed',
            fields: {'kind': kind.name, 'path': saved, 'bytes': bytes.length},
          );
      if (saved != null) _message('备份已导出');
    } catch (error, stack) {
      ref
          .read(appLogProvider)
          .record(
            LogLevel.error,
            'backup',
            'export_failed',
            fields: {'kind': kind.name, 'selected': selected},
            error: error,
            stack: stack,
          );
      _message('导出失败');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _import(BackupKind kind) {
    final log = ref.read(appLogProvider);
    return log.inOperation(log.newOperation(), () => _performImport(kind));
  }

  Future<void> _performImport(BackupKind kind) async {
    final log = ref.read(appLogProvider);
    String? inputName;
    setState(() => _selecting = true);
    try {
      // System MIME filters do not recognize Oho's custom extensions.
      // Validate the archive contents and backup kind after selection instead.
      final file = await FilePicker.pickFile();
      if (file == null || !mounted) return;
      inputName = file.name;
      final backup = await log.withContext(
        {'path': file.name},
        () => ref
            .read(backupViewModelProvider.notifier)
            .inspect(
              file.readAsByteStream(),
              kind,
              requestPassword: () => _password(),
            ),
      );
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('恢复备份'),
          content: Text(
            '备份时间：${backup.createdAt.toLocal()}\n'
            '收藏 ${backup.comics} 部，分组 ${backup.lists} 个，图片 ${backup.images} 张\n'
            '${backup.sources > 0 ? '包含 ${backup.sources} 个漫画源和登录信息\n' : ''}'
            '${kind == BackupKind.app ? '历史 ${backup.history} 条，稍后再看 ${backup.readLater} 部，追更 ${backup.following} 部，设置 ${backup.settings} 项' : ''}',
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
            FilledButton(
              style: destructiveButtonStyle(context, filled: true),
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
      final warning = await log.withContext(
        {'path': file.name},
        () => ref
            .read(backupViewModelProvider.notifier)
            .restore(backup, replace: replace),
      );
      if (warning != null) {
        log.record(
          LogLevel.warning,
          'backup',
          'refresh_failed',
          message: warning,
        );
      }
      _message('导入成功');
    } on BackupCancelled {
      return;
    } catch (error, stack) {
      log.record(
        LogLevel.error,
        'backup',
        'import_failed',
        fields: {'kind': kind.name, 'path': inputName},
        error: error,
        stack: stack,
      );
      _message(
        error is FormatException && error.message == '密码错误或备份已损坏'
            ? error.message
            : '导入失败',
      );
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
