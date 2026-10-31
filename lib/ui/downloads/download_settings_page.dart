import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

class DownloadSettingsPage extends ConsumerWidget {
  const DownloadSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('下载')),
      body: downloads == null
          ? const Center(child: Text('下载尚未初始化'))
          : ListenableBuilder(
              listenable: downloads.model,
              builder: (context, _) => ListView(
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.wifi),
                    title: const Text('仅 Wi-Fi 下载'),
                    subtitle: const Text('关闭后允许使用移动网络'),
                    value: downloads.wifiOnly,
                    onChanged: (value) async {
                      try {
                        await downloads.setWifiOnly(value);
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('保存失败：$error')),
                          );
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
    );
  }
}
