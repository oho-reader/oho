import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/settings/selection_list_tile.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

class ReaderSettingsPage extends ConsumerWidget {
  const ReaderSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerSettingsProvider);
    final controller = ref.read(readerSettingsProvider.notifier);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('阅读器')),
      body: ListView(
        children: [
          SelectionListTile<ReadingMode>(
            title: '阅读模式',
            value: settings.mode,
            options: [
              for (final mode in ReadingMode.values)
                SelectionOption(value: mode, label: mode.label),
            ],
            onSelected: controller.setMode,
          ),
          const Divider(),
          SwitchListTile(
            title: const Text('点击翻页'),
            value: settings.tapToTurn,
            onChanged: controller.setTapToTurn,
          ),
          SwitchListTile(
            title: const Text('双击缩放'),
            value: settings.doubleTapZoom,
            onChanged: controller.setDoubleTapZoom,
          ),
          SwitchListTile(
            title: const Text('长按缩放'),
            value: settings.longPressZoom,
            onChanged: controller.setLongPressZoom,
          ),
          const Divider(),
          ListTile(
            title: const Text('预加载页数'),
            trailing: Text(
              '${settings.preloadPages} 页',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: settings.preloadPages.toDouble(),
              max: ReaderSettings.maxPreloadPages.toDouble(),
              divisions: ReaderSettings.maxPreloadPages,
              label: '${settings.preloadPages} 页',
              semanticFormatterCallback: (value) => '预加载 ${value.round()} 页',
              onChanged: (value) => controller.setPreloadPages(value.round()),
            ),
          ),
        ],
      ),
    );
  }
}
