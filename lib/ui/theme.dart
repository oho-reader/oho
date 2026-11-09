import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/settings.dart';

/// Shares platform colors and palette resolution with the theme previews.
class AppColorSchemes extends InheritedWidget {
  const AppColorSchemes({
    super.key,
    this.lightDynamic,
    this.darkDynamic,
    required super.child,
  });

  final ColorScheme? lightDynamic;
  final ColorScheme? darkDynamic;

  static AppColorSchemes of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppColorSchemes>()!;

  ColorScheme resolve(ThemePalette palette, Brightness brightness) {
    if (palette == ThemePalette.dynamicColors) {
      final dynamicScheme = brightness == Brightness.dark
          ? darkDynamic
          : lightDynamic;
      if (dynamicScheme != null) return dynamicScheme;
    }
    return ColorScheme.fromSeed(
      seedColor: Color(palette.seed ?? ThemePalette.pink.seed!),
      brightness: brightness,
    );
  }

  @override
  bool updateShouldNotify(AppColorSchemes oldWidget) =>
      lightDynamic != oldWidget.lightDynamic ||
      darkDynamic != oldWidget.darkDynamic;
}

ThemeData buildAppTheme(ColorScheme colors) => ThemeData(
  colorScheme: colors,
  floatingActionButtonTheme: FloatingActionButtonThemeData(
    backgroundColor: colors.primaryContainer,
    foregroundColor: colors.onPrimaryContainer,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    sizeConstraints: const BoxConstraints.tightFor(width: 56, height: 56),
    iconSize: 24,
    elevation: 6,
    focusElevation: 6,
    hoverElevation: 8,
    highlightElevation: 6,
    disabledElevation: 6,
  ),
  appBarTheme: AppBarThemeData(
    backgroundColor: colors.surfaceContainer,
    foregroundColor: colors.onSurface,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
  ),
);
