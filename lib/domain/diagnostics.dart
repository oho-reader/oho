enum LogLevel { debug, info, warning, error }

/// A readable operation with its original diagnostic evidence.
class LogEntry {
  const LogEntry({
    required this.id,
    required this.time,
    required this.level,
    required this.scope,
    required this.event,
    required this.session,
    required this.details,
    this.title,
    this.summary = '',
    this.sourceId,
    this.sourceName,
    this.operation,
    this.parent,
    this.causeOperation,
    this.contextOnly = false,
    this.evidence = const [],
  });

  final String id;
  final DateTime time;
  final LogLevel level;
  final String scope;
  final String event;
  final String session;
  final String? title;
  final String summary;
  final String? sourceId;
  final String? sourceName;
  final String? operation;
  final String? parent;
  final String? causeOperation;
  final bool contextOnly;
  final String details;
  final List<LogEntry> evidence;

  bool get isProblem => level.index >= LogLevel.warning.index;
  String get heading => title ?? '$scope.${event.replaceAll('_', ' ')}';
  String get text =>
      '${time.toLocal().toIso8601String()} [${level.name}] $heading'
      '${sourceId == null ? '' : ' [${sourceName ?? sourceId} ($sourceId)]'}'
      '\n${summary.isEmpty ? '' : '$summary\n'}session: $session\n$details'
      '${evidence.isEmpty ? '' : '\n\nEvidence (${evidence.length} events, oldest first):\n${evidence.map((e) => e.text).join('\n\n')}'}';
}

class DiagnosticsHistory {
  const DiagnosticsHistory(this.entries, {required this.storageAvailable});
  final List<LogEntry> entries;
  final bool storageAvailable;
}

class LogFilter {
  LogFilter({
    Set<LogLevel> levels = const {},
    Set<String> scopes = const {},
    Set<String> sources = const {},
    this.query = '',
    this.problemsOnly = false,
    this.includeContext = false,
  }) : levels = Set.unmodifiable(levels),
       scopes = Set.unmodifiable(scopes),
       sources = Set.unmodifiable(sources);

  final Set<LogLevel> levels;
  final Set<String> scopes;
  final Set<String> sources;
  final String query;
  final bool problemsOnly;
  final bool includeContext;

  bool matches(LogEntry entry) =>
      (!problemsOnly || entry.isProblem) &&
      (includeContext || !entry.contextOnly || entry.isProblem) &&
      (levels.isEmpty || levels.contains(entry.level)) &&
      (scopes.isEmpty ||
          scopes.contains(entry.scope) ||
          entry.evidence.any((e) => scopes.contains(e.scope))) &&
      (sources.isEmpty || sources.contains(entry.sourceId ?? '')) &&
      (query.trim().isEmpty ||
          entry.text.toLowerCase().contains(query.trim().toLowerCase()));
}
