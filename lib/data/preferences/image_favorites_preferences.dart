import 'package:oho/data/stores/preferences_store.dart';

class ImageFavoritesPreferences {
  ImageFavoritesPreferences(this._store);

  static const layoutKey = 'image_favorites.masonry';
  final PreferencesStore _store;

  Future<bool> loadMasonry() async => await _store.getBool(layoutKey) ?? false;
  Future<void> setMasonry(bool value) => _store.setBool(layoutKey, value);
}
