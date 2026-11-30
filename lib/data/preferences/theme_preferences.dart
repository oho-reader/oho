import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/settings.dart';

typedef ThemePreferencesState = ({ThemeAppearance mode, ThemePalette palette});

class ThemePreferences extends PreferenceNotifier<ThemePreferencesState> {
  ThemePreferences({PreferencesStore? store, super.log})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.themeSettings},
        initialState: (
          mode: ThemeAppearance.system,
          palette: ThemePalette.pink,
        ),
        kind: 'theme',
        loadErrorMessage: '读取主题设置失败，已使用默认设置',
        saveErrorMessage: '未能保存主题设置，重启后可能丢失',
      );

  static const storageKey = 'theme.settings';

  ThemeAppearance get mode => state.mode;
  ThemePalette get palette => state.palette;

  static Future<ThemePreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) => PreferenceNotifier.init(ThemePreferences(store: store, log: log));

  Future<void> setMode(ThemeAppearance mode) =>
      mutate((s) => (mode: mode, palette: s.palette));

  Future<void> setPalette(ThemePalette palette) =>
      mutate((s) => (mode: s.mode, palette: palette));

  @override
  Future<ThemePreferencesState> decode(PreferenceReader reader) async {
    final json = await reader.getJsonMap(PrefKeys.themeSettings);
    return (
      mode:
          ThemeAppearance.values
              .where((m) => m.name == json?['mode'])
              .firstOrNull ??
          ThemeAppearance.system,
      palette:
          ThemePalette.values
              .where((p) => p.name == json?['palette'])
              .firstOrNull ??
          ThemePalette.pink,
    );
  }

  @override
  Future<void> encode(PreferenceWriter writer, ThemePreferencesState value) =>
      writer.setJsonMap(PrefKeys.themeSettings, {
        'mode': value.mode.name,
        'palette': value.palette.name,
      });
}
