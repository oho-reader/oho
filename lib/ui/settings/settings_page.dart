import 'package:material_ui/material_ui.dart';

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
          title: const Text('下载与缓存'),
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
