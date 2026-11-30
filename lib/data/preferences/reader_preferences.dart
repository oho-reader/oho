import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/reader.dart';

/// Owns the loaded reader settings and persists changes through [PreferencesStore].
class ReaderPreferences extends PreferenceNotifier<ReaderSettings> {
  ReaderPreferences({PreferencesStore? store, super.log})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.readerSettings},
        initialState: const ReaderSettings(),
        kind: 'reader',
        loadErrorMessage: '读取阅读器设置失败，已使用默认设置',
        saveErrorMessage: '未能保存阅读器设置，重启后可能丢失',
      );

  static const storageKey = 'reader.settings';

  ReaderSettings get settings => state;

  static Future<ReaderPreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) => PreferenceNotifier.init(ReaderPreferences(store: store, log: log));

  Future<void> setMode(ReadingMode mode) =>
      mutate((s) => s.copyWith(mode: mode));

  Future<void> setPreloadPages(int count) {
    if (count < 0 || count > ReaderSettings.maxPreloadPages) {
      throw ArgumentError.value(count, 'count', '不支持的预加载页数');
    }
    return mutate((s) => s.copyWith(preloadPages: count));
  }

  Future<void> setTapToTurn(bool enabled) =>
      mutate((s) => s.copyWith(tapToTurn: enabled));

  Future<void> setDoubleTapZoom(bool enabled) =>
      mutate((s) => s.copyWith(doubleTapZoom: enabled));

  Future<void> setLongPressZoom(bool enabled) =>
      mutate((s) => s.copyWith(longPressZoom: enabled));

  @override
  Future<ReaderSettings> decode(PreferenceReader reader) async {
    final json = await reader.getJsonMap(PrefKeys.readerSettings);
    return json == null
        ? const ReaderSettings()
        : ReaderSettings.fromJson(json);
  }

  @override
  Future<void> encode(PreferenceWriter writer, ReaderSettings value) =>
      writer.setJsonMap(PrefKeys.readerSettings, value.toJson());
}
