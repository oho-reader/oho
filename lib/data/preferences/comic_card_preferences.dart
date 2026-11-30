import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';

typedef ComicCardPreferencesState = ({
  bool showFavoriteBadge,
  bool showProgressBadge,
});

class ComicCardPreferences
    extends PreferenceNotifier<ComicCardPreferencesState> {
  ComicCardPreferences({PreferencesStore? store, super.log})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.comicCardSettings},
        initialState: (showFavoriteBadge: true, showProgressBadge: true),
        kind: 'comic_cards',
        loadErrorMessage: '读取漫画卡片设置失败，已使用默认设置',
        saveErrorMessage: '未能保存漫画卡片设置，重启后可能丢失',
      );

  static const storageKey = 'comic_cards.settings';

  bool get showFavoriteBadge => state.showFavoriteBadge;
  bool get showProgressBadge => state.showProgressBadge;

  static Future<ComicCardPreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) => PreferenceNotifier.init(ComicCardPreferences(store: store, log: log));

  Future<void> setShowFavoriteBadge(bool value) => mutate(
    (s) => (showFavoriteBadge: value, showProgressBadge: s.showProgressBadge),
  );

  Future<void> setShowProgressBadge(bool value) => mutate(
    (s) => (showFavoriteBadge: s.showFavoriteBadge, showProgressBadge: value),
  );

  @override
  Future<ComicCardPreferencesState> decode(PreferenceReader reader) async {
    final json = await reader.getJsonMap(PrefKeys.comicCardSettings);
    return (
      showFavoriteBadge: json?['showFavoriteBadge'] is bool
          ? json!['showFavoriteBadge'] as bool
          : true,
      showProgressBadge: json?['showProgressBadge'] is bool
          ? json!['showProgressBadge'] as bool
          : true,
    );
  }

  @override
  Future<void> encode(
    PreferenceWriter writer,
    ComicCardPreferencesState value,
  ) => writer.setJsonMap(PrefKeys.comicCardSettings, {
    'showFavoriteBadge': value.showFavoriteBadge,
    'showProgressBadge': value.showProgressBadge,
  });
}
