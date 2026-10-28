import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.onOpenSources,
    required this.onOpenReaderSettings,
    required this.onOpenExploreSettings,
  });

  final VoidCallback onOpenSources;
  final VoidCallback onOpenReaderSettings;
  final VoidCallback onOpenExploreSettings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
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
