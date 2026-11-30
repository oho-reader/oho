import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';

final diagnosticsViewModelProvider = Provider.autoDispose
    .family<DiagnosticsViewModel, AppLog>((ref, log) {
      final model = DiagnosticsViewModel(
        ref.watch(diagnosticsRepositoryProvider(log)),
      );
      ref.onDispose(model.dispose);
      return model;
    });

class DiagnosticsViewModel extends ChangeNotifier {
  DiagnosticsViewModel(this.repository) {
    repository.log.addListener(_onRecords);
    unawaited(refresh());
  }

  final DiagnosticsRepository repository;
  bool _disposed = false;
  Future<void>? _reading;
  Timer? _updates;
  bool holdUpdates = false;
  bool hasNewRecords = false;

  bool get verbose => repository.log.verbose;

  void setVerbose(bool value) {
    repository.log.verbose = value;
    notifyListeners();
  }

  void _onRecords() {
    if (_disposed) return;
    if (holdUpdates) {
      hasNewRecords = true;
      notifyListeners();
      return;
    }
    _updates ??= Timer(const Duration(milliseconds: 300), () {
      _updates = null;
      if (holdUpdates) {
        hasNewRecords = true;
        notifyListeners();
      } else {
        unawaited(refresh(automatic: true));
      }
    });
  }

  Future<void> showNewRecords() async {
    holdUpdates = false;
    hasNewRecords = false;
    notifyListeners();
    await refresh();
  }

  int _generation = 0;
  bool loading = true;
  String? error;
  bool storageAvailable = true;
  List<LogEntry> entries = const [];
  List<LogEntry> visible = const [];
  LogFilter filter = LogFilter();

  List<LogLevel> get levels => LogLevel.values;

  Set<String> get tags => {
    ...entries.map((entry) => entry.tag),
    ...filter.tags,
  };

  Set<String> get sourceIds => {
    '',
    ...entries.map((entry) => entry.sourceId).nonNulls,
    ...filter.sources,
  };

  Future<void> refresh({bool automatic = false}) =>
      _reading ??= _refresh(automatic: automatic)
          .whenComplete(() => _reading = null);

  Future<void> _refresh({required bool automatic}) async {
    if (_disposed) return;
    final generation = _generation;
    final revision = repository.log.revision;
    try {
      final history = await repository.read();
      if (_disposed || generation != _generation) return;
      if (automatic && holdUpdates) {
        hasNewRecords = true;
        notifyListeners();
        return;
      }
      final changed =
          !identical(entries, history.entries) ||
          error != null ||
          loading ||
          storageAvailable != history.storageAvailable;
      entries = history.entries;
      storageAvailable = history.storageAvailable;
      error = null;
      loading = false;
      if (changed) {
        _filter();
        notifyListeners();
      }
    } catch (failure, stack) {
      if (!_disposed && generation == _generation) {
        if (error == null) {
          repository.log.error(
            'logging',
            'Read diagnostic history failed',
            error: failure,
            stack: stack,
          );
        }
        loading = false;
        error = '无法读取日志，请重试';
        notifyListeners();
      }
    } finally {
      if (!_disposed && error == null && repository.log.revision != revision) {
        _onRecords();
      }
    }
  }

  void setFilter({
    Set<LogLevel>? levels,
    Set<String>? tags,
    Set<String>? sources,
    String? query,
  }) {
    filter = LogFilter(
      levels: levels ?? filter.levels,
      tags: tags ?? filter.tags,
      sources: sources ?? filter.sources,
      query: query ?? filter.query,
    );
    _filter();
    notifyListeners();
  }

  void _filter() => visible = List.unmodifiable(entries.where(filter.matches));

  Future<void> clear() async {
    _generation++;
    await repository.clear();
    if (_disposed) return;
    entries = const [];
    visible = const [];
    hasNewRecords = false;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _updates?.cancel();
    repository.log.removeListener(_onRecords);
    super.dispose();
  }
}
