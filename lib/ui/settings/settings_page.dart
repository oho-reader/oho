import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _ClearCoverCacheTile extends ConsumerStatefulWidget {
  const _ClearCoverCacheTile();

  @override
  ConsumerState<_ClearCoverCacheTile> createState() =>
      _ClearCoverCacheTileState();
}

class _ClearCoverCacheTileState extends ConsumerState<_ClearCoverCacheTile> {
  bool _clearing = false;

  Future<void> _clear() async {
    if (_clearing) return;
    final cache = ref.read(coverCacheProvider);
    final beforeBytes = cache.totalBytes;
    setState(() => _clearing = true);
    try {
      await cache.clear();
      PaintingBinding.instance.imageCache.clear();
      if (!mounted) return;
      final message = beforeBytes > 0
          ? '已清除封面缓存（释放 ${_formatBytes(beforeBytes)}）'
          : '已清除封面缓存';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('清除封面缓存失败：$error')));
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cache = ref.watch(coverCacheProvider);
    return ListenableBuilder(
      listenable: cache,
      builder: (context, _) {
        final bytes = cache.totalBytes;
        final subtitle = _clearing
            ? '正在清除...'
            : bytes > 0
            ? '已缓存 ${_formatBytes(bytes)}'
            : '暂无缓存';
        return ListTile(
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const Text('清除封面缓存'),
          subtitle: Text(subtitle),
          onTap: _clearing ? null : _clear,
        );
      },
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.onOpenAppearanceSettings,
    required this.onOpenBrowsingSettings,
    required this.onOpenReaderSettings,
    required this.onOpenDownloadSettings,
    required this.onOpenSources,
    required this.onOpenBackup,
    required this.onOpenSecurityDiagnostics,
    required this.onOpenAbout,
  });

  final VoidCallback onOpenAppearanceSettings;
  final VoidCallback onOpenBrowsingSettings;
  final VoidCallback onOpenReaderSettings;
  final VoidCallback onOpenDownloadSettings;
  final VoidCallback onOpenSources;
  final VoidCallback onOpenBackup;
  final VoidCallback onOpenSecurityDiagnostics;
  final VoidCallback onOpenAbout;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('设置')),
    body: ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.palette_outlined),
          title: const Text('外观与布局'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenAppearanceSettings,
        ),
        ListTile(
          leading: const Icon(Icons.explore_outlined),
          title: const Text('浏览与搜索'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenBrowsingSettings,
        ),
        ListTile(
          leading: const Icon(Icons.chrome_reader_mode_outlined),
          title: const Text('阅读器'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenReaderSettings,
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('下载'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenDownloadSettings,
        ),
        ListTile(
          leading: const Icon(Icons.extension_outlined),
          title: const Text('漫画源'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenSources,
        ),
        const Divider(),
        const _ClearCoverCacheTile(),
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('备份与恢复'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenBackup,
        ),
        ListTile(
          leading: const Icon(Icons.security_outlined),
          title: const Text('安全与诊断'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenSecurityDiagnostics,
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('关于'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenAbout,
        ),
      ],
    ),
  );
}
