import 'package:flutter/material.dart';

import '../../../preferences/reader.dart';
import '../../../preferences/reader_settings.dart';

class ReaderSettingsPage extends StatelessWidget {
  const ReaderSettingsPage({super.key, required this.preferences});

  final ReaderPreferences preferences;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('阅读器设置')),
      body: ListenableBuilder(
        listenable: preferences,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const Expanded(child: Text('阅读模式')),
                DropdownButton<ReadingMode>(
                  value: preferences.settings.mode,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final mode in ReadingMode.values)
                      DropdownMenuItem(value: mode, child: Text(mode.label)),
                  ],
                  onChanged: (mode) {
                    if (mode != null) preferences.setMode(mode);
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                const Expanded(child: Text('预加载页数')),
                Text('${preferences.settings.preloadPages} 页'),
              ],
            ),
            Slider(
              value: preferences.settings.preloadPages.toDouble(),
              max: ReaderSettings.maxPreloadPages.toDouble(),
              divisions: ReaderSettings.maxPreloadPages,
              label: '${preferences.settings.preloadPages} 页',
              semanticFormatterCallback: (value) => '预加载 ${value.round()} 页',
              onChanged: (value) => preferences.setPreloadPages(value.round()),
            ),
            const SizedBox(height: 12),
            const Text('设置对所有漫画生效。本地漫画始终整章预加载，不受预加载页数影响。'),
          ],
        ),
      ),
    );
  }
}
