enum LogLevel { debug, info, warning, error }

/// An immutable diagnostic event, independent of its on-disk representation.
class LogEntry {
  const LogEntry({
    required this.id,
    required this.time,
    required this.level,
    required this.scope,
    required this.event,
    required this.session,
    required this.details,
    this.sourceId,
    this.sourceName,
  });

  final String id;
  final DateTime time;
  final LogLevel level;
  final String scope;
  final String event;
  final String session;
  final String? sourceId;
  final String? sourceName;
  final String details;

  String get text =>
      '${time.toLocal().toIso8601String()} [${level.name}] $scope.$event'
      '${sourceId == null ? '' : ' [${sourceName ?? sourceId} ($sourceId)]'}'
      '\nsession: $session\n$details';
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
  }) : levels = Set.unmodifiable(levels),
       scopes = Set.unmodifiable(scopes),
       sources = Set.unmodifiable(sources);

  final Set<LogLevel> levels;
  final Set<String> scopes;
  final Set<String> sources;
  final String query;

  bool matches(LogEntry entry) =>
      (levels.isEmpty || levels.contains(entry.level)) &&
      (scopes.isEmpty || scopes.contains(entry.scope)) &&
      (sources.isEmpty || sources.contains(entry.sourceId ?? '')) &&
      (query.trim().isEmpty ||
          entry.text.toLowerCase().contains(query.trim().toLowerCase()));
}
