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
    unawaited(refresh());
  }

  final DiagnosticsRepository repository;
  bool _disposed = false;
  bool _reading = false;
  int _generation = 0;
  bool loading = true;
  String? error;
  bool storageAvailable = true;
  List<LogEntry> entries = const [];
  List<LogEntry> visible = const [];
  LogFilter filter = LogFilter();

  List<LogLevel> get levels => LogLevel.values
      .where((level) => repository.log.debugBuild || level != LogLevel.debug)
      .toList();

  Map<String, String> get sources {
    final names = <String, String>{'': '应用（无漫画源）'};
    for (final entry in entries) {
      final id = entry.sourceId;
      if (id == null) continue;
      names.putIfAbsent(id, () => id);
      if (entry.sourceName != null) names[id] = '${entry.sourceName} ($id)';
    }
    for (final id in filter.sources) {
      names.putIfAbsent(id, () => id);
    }
    return names;
  }

  Set<String> get scopes => {
    ...entries.map((entry) => entry.scope),
    ...filter.scopes,
  };

  Future<void> refresh() async {
    if (_disposed || _reading) return;
    _reading = true;
    final generation = _generation;
    try {
      final history = await repository.read();
      if (_disposed || generation != _generation) return;
      final changed =
          !identical(entries, history.entries) || error != null || loading;
      entries = history.entries;
      storageAvailable = history.storageAvailable;
      error = null;
      loading = false;
      if (changed) {
        _filter();
        notifyListeners();
      }
    } catch (_) {
      if (!_disposed && generation == _generation) {
        loading = false;
        error = '无法读取日志，请重试';
        notifyListeners();
      }
    } finally {
      _reading = false;
    }
  }

  void setFilter({
    Set<LogLevel>? levels,
    Set<String>? scopes,
    Set<String>? sources,
    String? query,
  }) {
    filter = LogFilter(
      levels: levels ?? filter.levels,
      scopes: scopes ?? filter.scopes,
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
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
