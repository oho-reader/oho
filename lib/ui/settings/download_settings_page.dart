import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/ui/core/settings/selection_list_tile.dart';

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
          title: const Text('封面缓存'),
          subtitle: Text(subtitle),
          enabled: !_clearing,
          onTap: _clearing ? null : _clear,
          trailing: FilledButton.tonal(
            onPressed: _clearing ? null : _clear,
            child: Text(_clearing ? '清除中' : '清除'),
          ),
        );
      },
    );
  }
}

class DownloadSettingsPage extends ConsumerWidget {
  const DownloadSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('下载与缓存')),
      body: ListView(
        children: [
          if (downloads == null)
            const ListTile(title: Text('下载尚未初始化'))
          else
            ListenableBuilder(
              listenable: downloads,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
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
          const Divider(),
          const _ClearCoverCacheTile(),
        ],
      ),
    );
  }
}
