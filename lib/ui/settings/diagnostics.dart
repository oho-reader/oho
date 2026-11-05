import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:path/path.dart' as p;

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key, required this.log});
  final AppLog log;

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  bool _clearing = false;

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空日志？'),
        content: const Text('已记录的诊断日志将被删除，不影响漫画、下载或阅读记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await widget.log.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日志已清空')));
      }
    } catch (error, stack) {
      widget.log.record(
        LogLevel.warning,
        'logging',
        'clear_failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法清空日志，请检查存储空间后重试')));
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('诊断')),
    body: ListenableBuilder(
      listenable: widget.log,
      builder: (context, _) => ListView(
        children: [
          SwitchListTile(
            title: const Text('详细诊断'),
            value: widget.log.detailed,
            onChanged: widget.log.setDetailed,
          ),
          if (!widget.log.storageAvailable)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('本地日志暂不可用'),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(child: ExportLogsButton(log: widget.log)),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _clearing ? null : _clear,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(_clearing ? '正在清空…' : '清空日志'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Also works on the bootstrap failure screen, without a ProviderScope/database.
class ExportLogsButton extends StatefulWidget {
  const ExportLogsButton({super.key, required this.log});
  final AppLog log;

  @override
  State<ExportLogsButton> createState() => _ExportLogsButtonState();
}

class _ExportLogsButtonState extends State<ExportLogsButton> {
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await widget.log.export();
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final saved = await FilePicker.saveFile(
        fileName: p.basename(file.path),
        bytes: bytes,
        mimeType: 'application/zip',
        dialogTitle: '保存诊断日志',
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日志已保存')));
      }
    } catch (error, stack) {
      widget.log.record(
        LogLevel.warning,
        'logging',
        'export_failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存日志，请检查存储空间后重试')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _busy ? null : _export,
    icon: const Icon(Icons.save_alt),
    label: Text(_busy ? '正在导出…' : '导出日志'),
  );
}
