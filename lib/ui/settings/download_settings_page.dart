import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/ui/core/settings/selection_list_tile.dart';

class DownloadSettingsPage extends ConsumerWidget {
  const DownloadSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('下载')),
      body: downloads == null
          ? const Center(child: Text('下载尚未初始化'))
          : ListenableBuilder(
              listenable: downloads,
              builder: (context, _) => ListView(
                children: [
                  SelectionListTile<int>(
                    title: '图片下载并发数',
                    value: downloads.concurrency,
                    options: [
                      for (
                        var value = 1;
                        value <= DownloadRepository.maxConcurrency;
                        value++
                      )
                        SelectionOption(value: value, label: '$value'),
                    ],
                    onSelected: (value) async {
                      try {
                        await downloads.setConcurrency(value);
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('保存失败：$error')),
                          );
                        }
                      }
                    },
                  ),
                  SwitchListTile(
                    title: const Text('仅 Wi-Fi 下载'),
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
