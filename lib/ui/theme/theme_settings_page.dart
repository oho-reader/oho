import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/theme.dart';

class ThemeSettingsPage extends ConsumerWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsModelProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('主题设置')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('外观', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
              ],
              selected: {ThemeMode.values.byName(settings.mode.name)},
              onSelectionChanged: (values) => settings.setMode(
                ThemeAppearance.values.byName(values.single.name),
              ),
            ),
            const SizedBox(height: 24),
            Text('主题颜色', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final color in ThemeColor.values)
                  ChoiceChip(
                    label: Text(color.label),
                    avatar: CircleAvatar(backgroundColor: Color(color.seed)),
                    selected: settings.color == color,
                    onSelected: (_) => settings.setColor(color),
                  ),
              ],
            ),
            if (settings.errorMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(settings.errorMessage!),
              ),
          ],
        ),
      ),
    );
  }
}
