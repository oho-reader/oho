import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HomeCard {
  history('历史'),
  readLater('稍后再看'),
  downloads('下载'),
  localComics('本地漫画');

  const HomeCard(this.label);
  final String label;
}

class HomeSettingsModel extends ChangeNotifier {
  HomeSettingsModel({SharedPreferencesAsync? store})
    : _store = store ?? SharedPreferencesAsync();

  static const storageKey = 'home.settings';
  final SharedPreferencesAsync _store;
  List<HomeCard> _order = HomeCard.values.toList();
  final Set<HomeCard> _hidden = {};
  final Set<HomeCard> _withoutThumbnails = {};
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _errorMessage;

  List<HomeCard> get order => List.unmodifiable(_order);
  bool isVisible(HomeCard card) => !_hidden.contains(card);
  bool showsThumbnails(HomeCard card) => !_withoutThumbnails.contains(card);
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  static Future<HomeSettingsModel> load([SharedPreferencesAsync? store]) async {
    final model = HomeSettingsModel(store: store);
    try {
      final raw = await model._store.getString(storageKey);
      if (raw != null) {
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) {
          Set<HomeCard> cards(dynamic names) => names is List
              ? HomeCard.values
                    .where((card) => names.contains(card.name))
                    .toSet()
              : {};
          final order = json['order'];
          if (order is List) {
            model._order = <HomeCard>{
              for (final name in order)
                ...HomeCard.values.where((card) => card.name == name),
              ...HomeCard.values,
            }.toList();
          }
          model._hidden.addAll(cards(json['hidden']));
          model._withoutThumbnails.addAll(cards(json['withoutThumbnails']));
        }
      }
    } on FormatException {
      // Invalid saved data uses defaults.
    } catch (error, stack) {
      debugPrint('读取首页设置失败：$error\n$stack');
      model._errorMessage = '读取首页设置失败，已使用默认设置';
    }
    return model;
  }

  Future<void> reorder(int oldIndex, int newIndex) {
    final card = _order.removeAt(oldIndex);
    _order.insert(newIndex, card);
    return _save();
  }

  Future<void> setVisible(HomeCard card, bool value) {
    value ? _hidden.remove(card) : _hidden.add(card);
    return _save();
  }

  Future<void> setThumbnails(HomeCard card, bool value) {
    value ? _withoutThumbnails.remove(card) : _withoutThumbnails.add(card);
    return _save();
  }

  Future<void> _save() {
    if (_disposed) throw StateError('HomeSettingsModel is disposed');
    final raw = jsonEncode({
      'order': _order.map((card) => card.name).toList(),
      'hidden': _hidden.map((card) => card.name).toList(),
      'withoutThumbnails': _withoutThumbnails.map((card) => card.name).toList(),
    });
    _errorMessage = null;
    notifyListeners();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, raw);
      } catch (error, stack) {
        debugPrint('保存首页设置失败：$error\n$stack');
        if (!_disposed) {
          _errorMessage = '未能保存首页设置，重启后可能丢失';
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
