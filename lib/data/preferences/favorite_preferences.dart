import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/settings.dart';

class FavoritePreferences extends PreferenceNotifier<FavoriteOpenAction> {
  FavoritePreferences({PreferencesStore? store})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.favoritesOpenAction},
        initialState: FavoriteOpenAction.menu,
        kind: 'favorites',
        saveErrorMessage: '未能保存收藏打开方式，重启后可能丢失',
      );

  static const storageKey = 'favorites.open_action';

  FavoriteOpenAction get openAction => state;

  static Future<FavoritePreferences> load([PreferencesStore? store]) =>
      PreferenceNotifier.init(FavoritePreferences(store: store));

  Future<void> setOpenAction(FavoriteOpenAction action) =>
      mutate((_) => action);

  @override
  Future<FavoriteOpenAction> decode(PreferenceReader reader) async {
    final name = await reader.get(PrefKeys.favoritesOpenAction);
    return FavoriteOpenAction.values
            .where((action) => action.name == name)
            .firstOrNull ??
        FavoriteOpenAction.menu;
  }

  @override
  Future<void> encode(PreferenceWriter writer, FavoriteOpenAction value) =>
      writer.set(PrefKeys.favoritesOpenAction, value.name);
}
