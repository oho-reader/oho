import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/theme/theme.dart';

class ThemeSettingsPage extends ConsumerWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsModelProvider);
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => ListenableBuilder(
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
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = (constraints.maxWidth / 80).floor().clamp(
                    2,
                    6,
                  );
                  final tileWidth =
                      (constraints.maxWidth - (columns - 1) * 12) / columns;
                  final brightness = Theme.of(context).brightness;
                  final dynamicScheme = brightness == Brightness.dark
                      ? darkDynamic
                      : lightDynamic;
                  return GridView.builder(
                    shrinkWrap: true,
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: tileWidth + 48,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: ThemePalette.values.length,
                    itemBuilder: (context, index) {
                      final palette = ThemePalette.values[index];
                      final scheme = palette == ThemePalette.dynamicColors
                          ? dynamicScheme ??
                                ColorScheme.fromSeed(
                                  seedColor: Color(ThemePalette.pink.seed!),
                                  brightness: brightness,
                                )
                          : ColorScheme.fromSeed(
                              seedColor: Color(palette.seed!),
                              brightness: brightness,
                            );
                      return _PaletteTile(
                        key: ValueKey(palette),
                        label: palette.label,
                        scheme: scheme,
                        selected: settings.palette == palette,
                        onTap: () => settings.setPalette(palette),
                      );
                    },
                  );
                },
              ),
              if (settings.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(settings.errorMessage!),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    super.key,
    required this.label,
    required this.scheme,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final ColorScheme scheme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    selected: selected,
    excludeSemantics: true,
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                  border: selected
                      ? Border.all(color: scheme.primary, width: 2)
                      : null,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ClipOval(
                        child: Column(
                          children: [
                            Expanded(
                              child: ColoredBox(
                                color: scheme.primary,
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ColoredBox(
                                      color: scheme.tertiary,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                  Expanded(
                                    child: ColoredBox(
                                      color: scheme.primaryContainer,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (selected)
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check,
                            color: scheme.primary,
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: Text(label, textAlign: TextAlign.center, maxLines: 2),
            ),
          ],
        ),
      ),
    ),
  );
}
