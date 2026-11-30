import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';

/// Shared lifecycle for [ChangeNotifier] preference models: disposal guards,
/// optimistic updates, serialized persistence via [PreferencesStore], error
/// reporting, and automatic reload on backup restore.
abstract class PreferenceNotifier<S> extends ChangeNotifier {
  PreferenceNotifier({
    required this.store,
    required Set<PreferenceKey<Object>> keys,
    required S initialState,
    required this.kind,
    required this.saveErrorMessage,
    this.loadErrorMessage,
    this.log,
  }) : _state = initialState {
    _unsubscribe = store.subscribe(keys, _reloadFromRestore);
  }

  @protected
  final PreferencesStore store;
  final AppLog? log;
  final String kind;
  final String? loadErrorMessage;
  final String saveErrorMessage;
  late final PreferenceUnsubscribe _unsubscribe;

  S _state;
  String? _errorMessage;
  Future<void> _pending = Future.value();
  int _generation = 0;
  bool _disposed = false;

  @protected
  S get state => _state;

  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pending;

  @protected
  Future<S> decode(PreferenceReader reader);

  @protected
  Future<void> encode(PreferenceWriter writer, S value);

  /// Loads initial state into [model], falling back to [initialState] on
  /// storage failure when [loadErrorMessage] is configured.
  static Future<M> init<M extends PreferenceNotifier<Object?>>(M model) async {
    try {
      final loaded = await model.decode(model.store);
      if (!model._disposed && model._generation == 0) {
        model._state = loaded;
        model._errorMessage = null;
      }
    } catch (error, stack) {
      if (model.loadErrorMessage == null) rethrow;
      if (!model.store.hasLog) {
        model.log?.record(
          LogLevel.warning,
          'preferences',
          'load_failed',
          fields: {'kind': model.kind},
          error: error,
          stack: stack,
        );
      }
      if (!model._disposed) {
        model._errorMessage = model.loadErrorMessage;
      }
    }
    return model;
  }

  Future<void> reload() async {
    await saved;
    if (_disposed) return;
    final gen = _generation;
    try {
      final loaded = await decode(store);
      if (!_disposed && _generation == gen) {
        _state = loaded;
        _errorMessage = null;
        notifyListeners();
      }
    } catch (error, stack) {
      if (loadErrorMessage == null) rethrow;
      if (!store.hasLog) {
        log?.record(
          LogLevel.warning,
          'preferences',
          'load_failed',
          fields: {'kind': kind},
          error: error,
          stack: stack,
        );
      }
      if (!_disposed && _generation == gen) {
        _errorMessage = loadErrorMessage;
        notifyListeners();
      }
    }
  }

  Future<void> _reloadFromRestore() async {
    await saved;
    if (_disposed) return;
    final gen = _generation;
    final loaded = await decode(store);
    if (!_disposed && _generation == gen) {
      _state = loaded;
      _errorMessage = null;
      notifyListeners();
    }
  }

  @protected
  Future<void> mutate(S Function(S current) transform) {
    if (_disposed) throw StateError('$runtimeType is disposed');
    final next = transform(_state);
    _state = next;
    final gen = ++_generation;
    _errorMessage = null;
    notifyListeners();
    return _pending = _pending.then((_) async {
      try {
        await encode(store, next);
        if (!_disposed && _generation == gen && _errorMessage != null) {
          _errorMessage = null;
          notifyListeners();
        }
      } catch (error, stack) {
        log?.record(
          LogLevel.error,
          'preferences',
          'save_failed',
          fields: {'kind': kind},
          error: error,
          stack: stack,
        );
        if (!_disposed) {
          _errorMessage = saveErrorMessage;
          notifyListeners();
        }
      }
    });
  }

  @override
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _unsubscribe();
    }
    super.dispose();
  }
}
