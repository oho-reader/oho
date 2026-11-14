import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

class ReaderSettingsPage extends ConsumerWidget {
  const ReaderSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerSettingsProvider);
    final controller = ref.read(readerSettingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('阅读器')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(child: Text('阅读模式')),
              DropdownButton<ReadingMode>(
                value: settings.mode,
                underline: const SizedBox.shrink(),
                items: [
                  for (final mode in ReadingMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: (mode) {
                  if (mode != null) controller.setMode(mode);
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('点击翻页'),
            subtitle: const Text('两端翻页，中间显示或隐藏工具栏'),
            value: settings.tapToTurn,
            onChanged: controller.setTapToTurn,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('双击缩放'),
            value: settings.doubleTapZoom,
            onChanged: controller.setDoubleTapZoom,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('长按缩放'),
            subtitle: const Text('长按放大，拖动查看，松手恢复'),
            value: settings.longPressZoom,
            onChanged: controller.setLongPressZoom,
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(child: Text('预加载页数')),
              Text('${settings.preloadPages} 页'),
            ],
          ),
          Slider(
            value: settings.preloadPages.toDouble(),
            max: ReaderSettings.maxPreloadPages.toDouble(),
            divisions: ReaderSettings.maxPreloadPages,
            label: '${settings.preloadPages} 页',
            semanticFormatterCallback: (value) => '预加载 ${value.round()} 页',
            onChanged: (value) => controller.setPreloadPages(value.round()),
          ),
        ],
      ),
    );
  }
}
