import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:share_plus/share_plus.dart';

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
            subtitle: const Text('临时记录 debug 日志，30 分钟后或重启后自动关闭。仍不记录凭据及阅读内容。'),
            value: widget.log.detailed,
            onChanged: widget.log.setDetailed,
          ),
          if (!widget.log.storageAvailable)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('本地日志暂不可用'),
              subtitle: Text('仍可尝试导出最近的内存日志。'),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ExportLogsButton(log: widget.log),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('清空日志'),
            enabled: !_clearing,
            onTap: _clearing ? null : _clear,
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '日志仅保存在本机，不自动上传。最多保留 5 个 2 MiB 文件，最长 7 天。导出包含诊断日志和应用、系统版本，不包含数据库、漫画源脚本或漫画内容。分享前请确认接收方可信。',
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
    // Capture a valid origin before awaiting; required by the iPad share sheet.
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : const Rect.fromLTWH(0, 0, 1, 1);
    setState(() => _busy = true);
    try {
      final file = await widget.log.export();
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/zip')],
          title: 'Oho 诊断日志',
          sharePositionOrigin: origin,
        ),
      );
      // Keep the snapshot for asynchronous receiving apps. Export cleanup is
      // bounded and runs on startup/next export, not immediately after sharing.
    } catch (error, stack) {
      widget.log.record(
        LogLevel.warning,
        'logging',
        'export_failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法导出或分享日志，请检查存储空间后重试')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _busy ? null : _export,
    icon: const Icon(Icons.ios_share),
    label: Text(_busy ? '正在导出…' : '导出日志'),
  );
}
