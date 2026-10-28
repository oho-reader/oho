import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

class SettingsPage extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          if (downloads != null)
            ListenableBuilder(
              listenable: downloads,
              builder: (context, _) => SwitchListTile(
                secondary: const Icon(Icons.wifi),
                title: const Text('仅 Wi-Fi 下载'),
                subtitle: const Text('关闭后允许使用移动网络'),
                value: downloads.wifiOnly,
                onChanged: (value) async {
                  try {
                    await downloads.setWifiOnly(value);
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('保存失败：$error')));
                    }
                  }
                },
              ),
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
