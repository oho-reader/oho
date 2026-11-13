import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/settings.dart';

class FavoritePreferences extends ChangeNotifier {
  FavoritePreferences({PreferencesStore? store})
    : _store = store ?? PreferencesStore();

  static const storageKey = 'favorites.open_action';
  final PreferencesStore _store;
  FavoriteOpenAction _openAction = FavoriteOpenAction.menu;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _errorMessage;

  FavoriteOpenAction get openAction => _openAction;
  Future<void> get saved => _pendingWrite;
  String? get errorMessage => _errorMessage;

  static Future<FavoritePreferences> load([PreferencesStore? store]) async {
    final model = FavoritePreferences(store: store);
    final name = await model._store.getString(storageKey);
    model._openAction =
        FavoriteOpenAction.values
            .where((action) => action.name == name)
            .firstOrNull ??
        FavoriteOpenAction.menu;
    return model;
  }

  Future<void> setOpenAction(FavoriteOpenAction action) {
    if (_disposed) throw StateError('FavoritePreferences is disposed');
    _openAction = action;
    _errorMessage = null;
    notifyListeners();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, action.name);
      } catch (_) {
        if (!_disposed) {
          _errorMessage = '未能保存收藏打开方式，重启后可能丢失';
          notifyListeners();
        }
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
