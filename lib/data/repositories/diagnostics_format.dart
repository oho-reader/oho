import 'dart:convert';

import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';

/// Decodes JSONL log records into newest-first flat [LogEntry] items.
List<LogEntry> decodeDiagnostics(List<String> lines) {
  final records = <LogEntry>[];
  final cutoff = DateTime.now().subtract(AppLog.retention);
  final seen = <String>{};

  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    try {
      final data = jsonDecode(line);
      if (data is! Map<String, dynamic>) continue;
      final level = LogLevel.values.byName(data['level'] as String);
      final time = DateTime.parse(data['time'] as String);
      if (time.isBefore(cutoff)) continue;
      final id = data['id'] as String;
      if (!seen.add(id)) continue;
      final rawFields = data['fields'];
      final fields = rawFields is Map
          ? Map<String, Object?>.unmodifiable(
              rawFields.map((k, v) => MapEntry('$k', v)),
            )
          : const <String, Object?>{};
      records.add(
        LogEntry(
          id: id,
          time: time,
          level: level,
          tag: data['tag'] as String,
          message: data['message'] as String,
          sourceId: data['source'] as String?,
          fields: fields,
          error: data['error'] as String?,
          stack: data['stack'] as String?,
        ),
      );
    } catch (_) {
      // Ignore malformed or legacy lines cleanly.
    }
  }

  records.sort((a, b) => -_chronological(a, b));
  return records;
}

int _chronological(LogEntry a, LogEntry b) {
  final time = a.time.compareTo(b.time);
  if (time != 0) return time;
  final aDash = a.id.lastIndexOf('-');
  final bDash = b.id.lastIndexOf('-');
  if (aDash > 0 &&
      bDash > 0 &&
      a.id.substring(0, aDash) == b.id.substring(0, bDash)) {
    final aSeq = int.tryParse(a.id.substring(aDash + 1)) ?? 0;
    final bSeq = int.tryParse(b.id.substring(bDash + 1)) ?? 0;
    return aSeq.compareTo(bSeq);
  }
  return a.id.compareTo(b.id);
}
