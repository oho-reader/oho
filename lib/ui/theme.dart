import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/settings.dart';

/// Keeps scroll boundaries fixed without stretch, glow, or platform bounce.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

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

/// Subtle immediate feedback, distinct from the stronger lifted-item state.
Color reorderPressColor(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.04);

/// Highlights the entire lifted item as soon as a reorder starts.
Widget buildReorderProxy(
  Widget child,
  int index,
  Animation<double> animation,
) => AnimatedBuilder(
  animation: animation,
  child: child,
  builder: (context, child) {
    final colors = Theme.of(context).colorScheme;
    final progress = Curves.easeInOut.transform(animation.value);
    return Material(
      color: Color.alphaBlend(
        colors.onSurface.withValues(alpha: 0.12 * progress),
        colors.surface,
      ),
      elevation: 6 * progress,
      child: child,
    );
  },
);

/// Keeps disabled actions muted while emphasizing enabled destructive actions.
ButtonStyle destructiveButtonStyle(
  BuildContext context, {
  bool filled = false,
}) {
  final colors = Theme.of(context).colorScheme;
  return ButtonStyle(
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return null;
      return filled ? colors.onError : colors.error;
    }),
    backgroundColor: filled
        ? WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.disabled) ? null : colors.error;
          })
        : null,
  );
}

/// Tight icon actions for dense rows, without the ordinary button padding.
ButtonStyle compactIconButtonStyle() => IconButton.styleFrom(
  minimumSize: const Size(36, 36),
  maximumSize: const Size(36, 36),
  padding: EdgeInsets.zero,
  iconSize: 20,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

ThemeData buildAppTheme(ColorScheme colors) => ThemeData(
  colorScheme: colors,
  materialTapTargetSize: MaterialTapTargetSize.padded,
  textTheme: const TextTheme(
    titleLarge: TextStyle(
      fontSize: 18,
      height: 1.3,
      fontWeight: FontWeight.w500,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w500,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      height: 1.3,
      fontWeight: FontWeight.w500,
    ),
    bodyLarge: TextStyle(fontSize: 14, height: 1.4),
    bodyMedium: TextStyle(fontSize: 14, height: 1.4),
    bodySmall: TextStyle(fontSize: 12, height: 1.3),
    labelLarge: TextStyle(fontSize: 14, height: 1.3),
    labelMedium: TextStyle(fontSize: 12, height: 1.3),
    labelSmall: TextStyle(fontSize: 11, height: 1.3),
  ),
  listTileTheme: const ListTileThemeData(
    contentPadding: EdgeInsets.symmetric(horizontal: 16),
    minTileHeight: 48,
    minVerticalPadding: 8,
    horizontalTitleGap: 12,
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(64, 40),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      iconSize: 18,
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(64, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      iconSize: 18,
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      iconSize: 18,
    ),
  ),
  chipTheme: ChipThemeData(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    labelPadding: const EdgeInsets.symmetric(horizontal: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    side: WidgetStateBorderSide.resolveWith(
      (states) => BorderSide(
        color: states.contains(WidgetState.selected)
            ? Colors.transparent
            : colors.outlineVariant,
      ),
    ),
    color: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return colors.onSurface.withValues(alpha: 0.08);
      }
      return states.contains(WidgetState.selected)
          ? colors.primaryContainer
          : colors.surfaceContainerLow;
    }),
    labelStyle: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? colors.onSurface.withValues(alpha: 0.38)
            : states.contains(WidgetState.selected)
            ? colors.onPrimaryContainer
            : colors.onSurfaceVariant,
      ),
    ),
    checkmarkColor: colors.onPrimaryContainer,
  ),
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
    centerTitle: false,
    backgroundColor: colors.surfaceContainer,
    foregroundColor: colors.onSurface,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
  ),
);
