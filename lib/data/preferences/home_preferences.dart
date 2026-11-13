import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/settings.dart';

class HomePreferences extends ChangeNotifier {
  HomePreferences({PreferencesStore? store, this.log})
    : _store = store ?? PreferencesStore();

  static const storageKey = 'home.settings';
  final PreferencesStore _store;
  final AppLog? log;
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

  static Future<HomePreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) async {
    final model = HomePreferences(store: store, log: log);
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
      log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'kind': 'home'},
        error: error,
        stack: stack,
      );
      model._errorMessage = '读取首页设置失败，已使用默认设置';
    }
    return model;
  }

  Future<void> reload() async {
    await saved;
    final loaded = await HomePreferences.load(store: _store, log: log);
    if (!_disposed) {
      _order = loaded._order;
      _hidden
        ..clear()
        ..addAll(loaded._hidden);
      _withoutThumbnails
        ..clear()
        ..addAll(loaded._withoutThumbnails);
      _errorMessage = loaded._errorMessage;
      notifyListeners();
    }
    loaded.dispose();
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
    if (_disposed) throw StateError('HomePreferences is disposed');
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
        log?.record(
          LogLevel.error,
          'preferences',
          'save_failed',
          fields: {'kind': 'home'},
          error: error,
          stack: stack,
        );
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
