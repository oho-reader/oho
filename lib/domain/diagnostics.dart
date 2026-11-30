import 'dart:convert';

enum LogLevel { debug, info, warning, error }

/// A flat, self-contained diagnostic log record.
class LogEntry {
  const LogEntry({
    required this.id,
    required this.time,
    required this.level,
    required this.tag,
    required this.message,
    this.sourceId,
    this.fields = const {},
    this.error,
    this.stack,
  });

  final String id;
  final DateTime time;
  final LogLevel level;
  final String tag;
  final String message;
  final String? sourceId;
  final Map<String, Object?> fields;
  final String? error;
  final String? stack;

  bool get isProblem => level.index >= LogLevel.warning.index;

  bool get hasDetails => fields.isNotEmpty || error != null || stack != null;

  String get levelLabel => switch (level) {
    LogLevel.debug => 'DEBUG',
    LogLevel.info => 'INFO',
    LogLevel.warning => 'WARN',
    LogLevel.error => 'ERROR',
  };

  String get scopeLabel => sourceId == null ? tag : '$tag:$sourceId';

  String get header =>
      '${_formatTime(time.toLocal())} [$levelLabel] [$scopeLabel] $message';

  String get detailsText {
    final buffer = StringBuffer();
    for (final entry in fields.entries) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write('  ${entry.key}: ${_formatFieldValue(entry.value)}');
    }
    if (error != null) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write('  error: ${_indentMultiline(error!)}');
    }
    if (stack != null && stack!.trimRight().isNotEmpty) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write('  stack:');
      for (final line in stack!.trimRight().split('\n')) {
        buffer.write('\n    $line');
      }
    }
    return buffer.toString();
  }

  String get text => hasDetails ? '$header\n$detailsText' : header;

  static String _formatTime(DateTime t) {
    final y = t.year.toString().padLeft(4, '0');
    final m = t.month.toString().padLeft(2, '0');
    final d = t.day.toString().padLeft(2, '0');
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    final ss = t.second.toString().padLeft(2, '0');
    final ms = t.millisecond.toString().padLeft(3, '0');
    return '$y-$m-$d $hh:$mm:$ss.$ms';
  }

  static String _formatFieldValue(Object? value) {
    if (value is String) return _indentMultiline(value);
    if (value is Map || value is List) {
      if (value is Map && value.length > 1) {
        final formatted = const JsonEncoder.withIndent('  ').convert(value);
        return _indentMultiline(formatted);
      }
      return jsonEncode(value);
    }
    return '$value';
  }

  static String _indentMultiline(String text) {
    if (!text.contains('\n')) return text;
    final lines = text.split('\n');
    return [
      lines.first,
      for (final line in lines.skip(1)) '    $line',
    ].join('\n');
  }
}

class DiagnosticsHistory {
  const DiagnosticsHistory(this.entries, {required this.storageAvailable});

  final List<LogEntry> entries;
  final bool storageAvailable;
}

class LogFilter {
  LogFilter({
    Set<LogLevel> levels = defaultLevels,
    Set<String> tags = const {},
    Set<String> sources = const {},
    this.query = '',
  }) : levels = Set.unmodifiable(levels),
       tags = Set.unmodifiable(tags),
       sources = Set.unmodifiable(sources);

  final Set<LogLevel> levels;
  final Set<String> tags;
  final Set<String> sources;
  final String query;

  static const defaultLevels = {
    LogLevel.debug,
    LogLevel.info,
    LogLevel.warning,
    LogLevel.error,
  };

  bool matches(LogEntry entry) {
    if (levels.isNotEmpty && !levels.contains(entry.level)) return false;
    if (tags.isNotEmpty && !tags.contains(entry.tag)) return false;
    if (sources.isNotEmpty && !sources.contains(entry.sourceId ?? '')) {
      return false;
    }
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty && !entry.text.toLowerCase().contains(q)) return false;
    return true;
  }
}
