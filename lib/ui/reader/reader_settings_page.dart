import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/reader/reader.dart';
import 'reader_controller.dart';

class ReaderSettingsPage extends ConsumerWidget {
  const ReaderSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerControllerProvider);
    final controller = ref.read(readerControllerProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('阅读器设置')),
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
          const SizedBox(height: 12),
          const Text('设置对所有漫画生效。本地漫画始终整章预加载，不受预加载页数影响。'),
        ],
      ),
    );
  }
}
