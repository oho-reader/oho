import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.onOpenSources,
    required this.onOpenReaderSettings,
    required this.onOpenExploreSettings,
    required this.onOpenDownloadSettings,
    required this.onOpenThemeSettings,
  });

  final VoidCallback onOpenSources;
  final VoidCallback onOpenReaderSettings;
  final VoidCallback onOpenExploreSettings;
  final VoidCallback onOpenDownloadSettings;
  final VoidCallback onOpenThemeSettings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('主题设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenThemeSettings,
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('下载设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenDownloadSettings,
          ),
          ListTile(
            leading: const Icon(Icons.explore_outlined),
            title: const Text('Explore'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenExploreSettings,
          ),
          ListTile(
            leading: const Icon(Icons.chrome_reader_mode_outlined),
            title: const Text('阅读器设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenReaderSettings,
          ),
          ListTile(
            leading: const Icon(Icons.extension_outlined),
            title: const Text('书源'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenSources,
          ),
        ],
      ),
    );
  }
}
