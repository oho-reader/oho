import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:package_info_plus/package_info_plus.dart';

typedef _Snapshot = ({DiagnosticsHistory history, int epoch});

/// Coordinates coherent log snapshots, decoding and plain-text exports.
/// Does not own the application logger.
class DiagnosticsRepository {
  DiagnosticsRepository(this.log);

  final AppLog log;
  int _revision = -1;
  int _cacheEpoch = 0;
  DateTime? _readAt;
  _Snapshot? _cached;
  Future<_Snapshot>? _reading;

  Future<DiagnosticsHistory> read() async => (await _snapshot()).history;

  Future<_Snapshot> _snapshot() async {
    if (_reading != null) return _reading!;
    final work = _load();
    _reading = work;
    try {
      return await work;
    } finally {
      _reading = null;
    }
  }

  Future<_Snapshot> _load() async {
    final cacheEpoch = _cacheEpoch;
    final revision = log.revision;
    if (_cached != null &&
        revision == _revision &&
        DateTime.now().difference(_readAt!) < const Duration(minutes: 1)) {
      return _cached!;
    }
    final snapshot = await log.snapshot();
    final entries = await compute(decodeDiagnostics, snapshot.lines);
    final result = (
      epoch: snapshot.epoch,
      history: DiagnosticsHistory(
        List.unmodifiable(entries),
        storageAvailable: snapshot.storageAvailable,
      ),
    );
    if (cacheEpoch == _cacheEpoch) {
      _revision = revision;
      _readAt = DateTime.now();
      _cached = result;
    }
    return result;
  }

  Future<void> clear() async {
    _cacheEpoch++;
    _cached = null;
    await log.clear();
    _cached = null;
  }

  Future<File> export({LogFilter? filter}) async {
    final snapshot = await _snapshot();
    final history = snapshot.history;
    final epoch = snapshot.epoch;
    final entries = history.entries
        .where((entry) => filter == null || filter.matches(entry))
        .toList();

    String version;
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version} (${info.buildNumber})';
    } catch (_) {
      version = 'unavailable';
    }

    final metadata = <String>[
      'Oho Logs',
      'App: $version',
      'System: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'Mode: ${log.debugBuild
          ? 'debug'
          : kProfileMode
          ? 'profile'
          : 'release'}',
      'Verbose: ${log.verbose ? 'on' : 'off'}',
      'Exported: ${DateTime.now().toIso8601String()}',
      'Scope: ${filter == null ? 'all' : 'filtered'}',
      if (filter != null) ...[
        if (filter.levels.isNotEmpty)
          'Levels: ${filter.levels.map((e) => e.name).join(', ')}',
        if (filter.tags.isNotEmpty) 'Tags: ${filter.tags.join(', ')}',
        if (filter.sources.isNotEmpty) 'Sources: ${filter.sources.join(', ')}',
        if (filter.query.trim().isNotEmpty) 'Keyword: ${filter.query.trim()}',
      ],
      'Entries: ${entries.length}',
    ];

    final text = await compute(_formatExport, (
      metadata: metadata,
      entries: entries,
    ));
    return log.saveExport(text, epoch: epoch);
  }
}

String _formatExport(({List<String> metadata, List<LogEntry> entries}) input) {
  final body = input.entries.map((entry) => entry.text).join('\n\n');
  return '${input.metadata.join('\n')}\n${'-' * 72}\n\n$body\n';
}
