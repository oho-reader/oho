import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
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
    final revision = log.revision;
    if (_cached != null &&
        revision == _revision &&
        DateTime.now().difference(_readAt!) < const Duration(minutes: 1)) {
      return _cached!;
    }
    final snapshot = await log.snapshot();
    final entries = await compute(_decodeEntries, (
      lines: snapshot.lines,
      debug: log.debugBuild,
    ));
    _revision = revision;
    _readAt = DateTime.now();
    return _cached = (
      epoch: snapshot.epoch,
      history: DiagnosticsHistory(
        List.unmodifiable(entries),
        storageAvailable: snapshot.storageAvailable,
      ),
    );
  }

  Future<void> clear() async {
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
      ],
      'Records: ${entries.length}',
    ];
    final text = await compute(_formatExport, (
      metadata: metadata.map((line) => LogRedaction.text(line)).toList(),
      entries: entries,
    ));
    return log.saveExport(text, epoch: epoch);
  }
}

List<LogEntry> _decodeEntries(({List<String> lines, bool debug}) input) {
  final entries = <LogEntry>[];
  final cutoff = DateTime.now().subtract(AppLog.retention);
  for (final line in input.lines) {
    try {
      final data = jsonDecode(line) as Map<String, dynamic>;
      final level = LogLevel.values.byName(data['level'] as String);
      if (level == LogLevel.debug && !input.debug) continue;
      final time = DateTime.parse(data['time'] as String);
      if (time.isBefore(cutoff)) continue;
      final details = StringBuffer();
      for (final key in ['operation', 'parent', 'reference', 'message']) {
        if (data[key] != null) details.writeln('$key: ${data[key]}');
      }
      if (data['fields'] case final Map fields) {
        for (final entry in fields.entries) {
          details.writeln('${entry.key}: ${entry.value}');
        }
      }
      for (final key in [
        'errorType',
        'errorCode',
        'osErrorCode',
        'error',
        'sourceStack',
        'stack',
      ]) {
        final value = data[key];
        if (value != null) {
          details.writeln('$key: $value');
        }
      }
      entries.add(
        LogEntry(
          id: data['id'] as String,
          time: time,
          level: level,
          scope: data['scope'] as String,
          event: data['event'] as String,
          session: data['session'] as String,
          sourceId: data['sourceId'] as String?,
          sourceName: data['sourceName'] as String?,
          details: details.toString().trimRight(),
        ),
      );
    } catch (_) {
      // An interrupted write must not make the remaining history unreadable.
    }
  }
  entries.sort((a, b) => b.time.compareTo(a.time));
  return entries;
}

String _formatExport(({List<String> metadata, List<LogEntry> entries}) input) =>
    '${input.metadata.join('\n')}\n\n'
    '${input.entries.map((entry) => entry.text).join('\n\n${'-' * 72}\n\n')}\n';
