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
    this.supportingEvidence = const [],
    this.raw = '',
    this.fields = const {},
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
  final List<LogEntry> supportingEvidence;
  final String raw;
  final Map<String, Object?> fields;

  Iterable<LogEntry> get allEvidence => [
    if (evidence.isEmpty) this else ...evidence,
    ...supportingEvidence,
  ];

  String get rawText => allEvidence
      .map((e) => e.raw)
      .where((line) => line.isNotEmpty)
      .toSet()
      .join('\n');

  static String _timeline(Iterable<LogEntry> records) => records
      .map(
        (e) =>
            '${e.time.toLocal().toIso8601String()} ${e.scope}.${e.event}\n${e.details}',
      )
      .join('\n\n');

  String get timeline =>
      '${evidence.isEmpty ? details : _timeline(evidence)}'
      '${supportingEvidence.isEmpty ? '' : '\n\nShared work evidence\n${_timeline(supportingEvidence)}'}';

  bool get isProblem => level.index >= LogLevel.warning.index;
  String get heading => title ?? '$scope.${event.replaceAll('_', ' ')}';
  String get overview =>
      '${time.toLocal().toIso8601String()} [${level.name}] $heading'
      '${sourceId == null ? '' : ' [${sourceName ?? sourceId} ($sourceId)]'}'
      '\n${summary.isEmpty ? '' : '$summary\n'}session: $session';
  String get text => '$overview\n$timeline';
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
    this.includeContext = false,
  }) : levels = Set.unmodifiable(levels),
       scopes = Set.unmodifiable(scopes),
       sources = Set.unmodifiable(sources);

  final Set<LogLevel> levels;
  final Set<String> scopes;
  final Set<String> sources;
  final String query;
  final bool includeContext;

  bool matches(LogEntry entry) =>
      (includeContext ||
          scopes.isNotEmpty ||
          query.trim().isNotEmpty ||
          entry.isProblem ||
          !entry.contextOnly) &&
      (levels.isEmpty || levels.contains(entry.level)) &&
      (scopes.isEmpty ||
          scopes.contains(entry.scope) ||
          entry.allEvidence.any((e) => scopes.contains(e.scope))) &&
      (sources.isEmpty ||
          sources.contains(entry.sourceId ?? '') ||
          entry.allEvidence.any((e) => sources.contains(e.sourceId ?? ''))) &&
      (query.trim().isEmpty ||
          entry.text.toLowerCase().contains(query.trim().toLowerCase()));
}
