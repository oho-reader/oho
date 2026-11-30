import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/settings/category_settings_page.dart';
import 'package:oho/ui/settings/explore_settings_page.dart';
import 'package:oho/ui/settings/home_settings_page.dart';

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themePreferencesProvider);
    final cards = ref.watch(comicCardPreferencesProvider);
    final schemes = AppColorSchemes.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([settings, cards]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('外观与布局')),
        body: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (settings.errorMessage case final message?) ...[
                    Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text('外观', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('跟随系统'),
                      ),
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
                          final scheme = schemes.resolve(palette, brightness);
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
                ],
              ),
            ),
            const Divider(),
            SwitchListTile(
              title: const Text('显示收藏角标'),
              value: cards.showFavoriteBadge,
              onChanged: cards.setShowFavoriteBadge,
            ),
            SwitchListTile(
              title: const Text('显示阅读进度角标'),
              value: cards.showProgressBadge,
              onChanged: cards.setShowProgressBadge,
            ),
            if (cards.errorMessage case final message?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const Divider(),
            ListTile(
              title: const Text('首页栏目'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const HomeSettingsPage()),
              ),
            ),
            ListTile(
              title: const Text('探索栏目'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const ExploreSettingsPage()),
              ),
            ),
            ListTile(
              title: const Text('分类栏目'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const CategorySettingsPage()),
              ),
            ),
          ],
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
