import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:package_info_plus/package_info_plus.dart';

typedef _Snapshot = ({DiagnosticsHistory history, int epoch});

/// Coordinates coherent log snapshots, presentation records and text exports.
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
    final entries = await compute(decodeDiagnostics, (
      lines: snapshot.lines,
      debug: log.debugBuild,
    ));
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
      'Oho diagnostics',
      'App: $version',
      'System: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'Mode: ${log.debugBuild
          ? 'debug'
          : kProfileMode
          ? 'profile'
          : 'release'}',
      'Exported: ${DateTime.now().toIso8601String()}',
      'Storage available: ${history.storageAvailable}',
      'Scope: ${filter == null ? 'all' : 'filtered'}',
      if (filter != null) ...[
        'Levels: ${filter.levels.map((e) => e.name).join(', ')}',
        'Categories: ${filter.scopes.join(', ')}',
        'Sources: ${filter.sources.join(', ')}',
        'Keyword: ${filter.query}',
        'Problems only: ${filter.problemsOnly}',
        'Include technical records: ${filter.includeContext}',
      ],
      'Operations: ${entries.length}',
      'Order: newest first; evidence within each operation: oldest first',
      'Local history: up to 7 days / approximately 10 MiB. Older history may have been removed.',
      'Privacy: redacted logs may still contain source names and URL paths.',
    ];
    final text = await compute(_formatExport, (
      metadata: metadata.map((line) => LogRedaction.text(line)).toList(),
      entries: entries,
    ));
    return log.saveExport(text, epoch: epoch);
  }
}

String _formatExport(({List<String> metadata, List<LogEntry> entries}) input) =>
    '${input.metadata.join('\n')}\n\n'
    '${input.entries.map((entry) => entry.text).join('\n\n${'-' * 72}\n\n')}\n';
