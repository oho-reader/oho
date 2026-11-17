import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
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
    final entries = await compute(_decodeSnapshot, (
      lines: snapshot.lines,
      debug: log.debugBuild,
      session: log.sessionId,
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
    final sessions = entries.map((e) => e.session).toSet();
    final sourceIds = entries
        .expand((e) => [e, ...e.allEvidence])
        .map((e) => e.sourceId)
        .nonNulls
        .toSet();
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
        'Include background events: ${filter.includeContext}',
      ],
      'Diagnostic entries: ${entries.length}',
      'Local history: up to 7 days / 200 MiB. Older history may have been removed.',
      'HTTP: selected headers, business parameters, response structure/counts and targeted error evidence; no full payload dumps.',
      'Authentication payloads: omitted. Invalid JSON: bounded syntax excerpts with scalar values masked. HTML: title and login/challenge indicators.',
      'Source arguments: explicit business fields only. Source messages: up to 1 MiB; larger messages retain both ends with byte ranges.',
      'Stacks: retained within the 16 MiB record limit. Binary payloads: type, size and URL only.',
      'Completeness: inspect logging events, truncation markers and unfinished operations.',
    ];
    final text = await compute(_formatExport, (
      metadata: metadata,
      entries: entries,
      environment: history.entries
          .expand((e) => e.allEvidence)
          .where(
            (e) =>
                (sessions.contains(e.session) ||
                    entries.isNotEmpty && e.event == 'record_unreadable') &&
                (e.sourceId == null || sourceIds.contains(e.sourceId)) &&
                (e.event == 'environment' ||
                    e.event == 'configuration' ||
                    e.scope == 'logging'),
          )
          .toList(),
    ));
    return log.saveExport(text, epoch: epoch);
  }
}

List<LogEntry> _decodeSnapshot(
  ({List<String> lines, bool debug, String session}) input,
) => decodeDiagnostics((
  lines: input.lines,
  debug: input.debug,
), currentSession: input.session);

String _formatExport(
  ({List<String> metadata, List<LogEntry> entries, List<LogEntry> environment})
  input,
) =>
    '${input.metadata.join('\n')}\n\n'
    '${input.entries.map((entry) => entry.overview).join('\n\n${'-' * 72}\n\n')}\n\n'
    '${input.environment.any((e) => e.scope == 'logging') ? 'Completeness notices\n${input.environment.where((e) => e.scope == 'logging').map((e) => e.overview).join('\n\n')}\n\n' : ''}'
    'Raw events (JSONL)\n'
    '${{...input.environment.expand((e) => e.rawText.split('\n')), ...input.entries.expand((e) => e.rawText.split('\n'))}.where((line) => line.isNotEmpty).join('\n')}\n';
