import 'dart:convert';

import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/domain/diagnostics.dart';

const _methods = {
  'getHome': 'Load home',
  'search': 'Search comics',
  'getList': 'Load comic list',
  'getComic': 'Load comic details',
  'getRecommendations': 'Load recommendations',
  'getChapter': 'Load chapter',
  'getGallery': 'Load gallery',
  'getThumbnails': 'Load thumbnails',
  'resolveImage': 'Resolve image',
  'resolveCover': 'Resolve cover',
  'transformImage': 'Transform image',
  'onImageError': 'Recover image',
  'getSettings': 'Load source settings',
  'getListFilters': 'Load filters',
  'getFavoriteComics': 'Load favorites',
  'getFavoriteFolders': 'Load folders',
  'getComments': 'Load comments',
  'getCommentReplies': 'Load replies',
  'resolveInput': 'Resolve input',
  'formatTagQuery': 'Format tag query',
  'getFavoriteStates': 'Load favorite status',
  'setFavorite': 'Update favorite',
  'getCategories': 'Load categories',
  'createFavoriteFolder': 'Create folder',
  'renameFavoriteFolder': 'Rename folder',
  'deleteFavoriteFolder': 'Delete folder',
  'addFavorite': 'Add favorite',
  'removeFavorite': 'Remove favorite',
  'removeFavoriteRecords': 'Remove favorites',
  'onAction': 'Run source action',
  'onSettingChanged': 'Update source setting',
};

const _events = {
  'app.starting': 'Application starting',
  'app.initializing': 'Initialize application',
  'app.initialized': 'Application ready',
  'app.flutter_error': 'Flutter rendering or framework failure',
  'app.unhandled_error': 'Unhandled asynchronous failure',
  'app.initialization_failed': 'Application startup failed',
  'app.initialization_cleanup_failed': 'Clean up failed startup failed',
  'app.shutdown_failed': 'Application shutdown failed',
  'app.privacy_reveal_failed': 'Reveal application window failed',
  'app.logging_stopped': 'Application diagnostics stopped',
  'source.load_failed': 'Load comic source failed',
  'source.script_message': 'Source diagnostic message',
  'source.script_log_rate_limited': 'Source diagnostic output rate limited',
  'download.command_failed': 'Update download task failed',
  'download.worker_failed': 'Download worker failed',
  'download.failed': 'Download chapter failed',
  'download.completed': 'Chapter download completed',
  'download.cancelled': 'Chapter download cancelled',
  'download.enqueue_finished': 'Download queue updated',
  'download.state_changed': 'Download task state changed',
  'download.retries': 'Download retry attempts',
  'reading.progress_save_failed': 'Save reading progress failed',
  'reading.progress_save_recovered': 'Reading progress saving recovered',
  'reading.page_load_failed': 'Load reading image failed',
  'import.started': 'Import comic started',
  'import.completed': 'Comic import completed',
  'import.failed': 'Import comic failed',
  'import.cleanup_failed': 'Clean up comic import failed',
  'comic_export.save_failed': 'Save exported comic failed',
  'comic_export.package_failed': 'Package comic for export failed',
  'comic_export.export_failed': 'Export comics failed',
  'comic_export.release_failed': 'Clean up comic export failed',
  'backup.export_failed': 'Export backup failed',
  'backup.import_failed': 'Restore backup failed',
  'backup.refresh_failed': 'Reload data after restoring backup failed',
  'preferences.load_failed': 'Load preferences failed',
  'preferences.save_failed': 'Save preferences failed',
  'logging.clear_failed': 'Clear diagnostic history failed',
  'logging.export_failed': 'Export diagnostics failed',
  'logging.records_dropped': 'Diagnostic records lost under load',
};

/// Decodes legacy and current records, then links only explicit causal IDs.
/// No time-window or message matching: independent retries remain independent.
List<LogEntry> decodeDiagnostics(({List<String> lines, bool debug}) input) {
  final records = <LogEntry>[];
  final cutoff = DateTime.now().subtract(AppLog.retention);
  final seen = <String>{};
  for (final line in input.lines) {
    try {
      final data = jsonDecode(line) as Map<String, dynamic>;
      void sanitize(Map map) {
        for (final key in map.keys.toList()) {
          final value = map[key];
          if (value is String) {
            map[key] = LogRedaction.text(
              value,
              limit: key == 'stack' || key == 'sourceStack' ? 12000 : 6000,
            );
          } else if (value is Map) {
            sanitize(value);
          }
        }
      }

      // Apply today's privacy policy to old persisted records too.
      sanitize(data);
      final level = LogLevel.values.byName(data['level'] as String);
      if (level == LogLevel.debug && !input.debug) continue;
      final time = DateTime.parse(data['time'] as String);
      if (time.isBefore(cutoff)) continue;
      final id = data['id'] as String;
      if (!seen.add(id)) continue;
      final scope = data['scope'] as String;
      final event = data['event'] as String;
      final fields = data['fields'] as Map? ?? const {};
      final method = fields['method'] as String?;
      final problem = level.index >= LogLevel.warning.index;
      final reason = data['errorCode'] ?? data['errorType'] ?? fields['state'];
      final action = scope == 'http'
          ? '${method ?? 'HTTP'} ${fields['url'] ?? 'request'}'
          : _methods[method] ?? '$scope: ${event.replaceAll('_', ' ')}';
      final title =
          data['title'] as String? ??
          (scope == 'source' && event.startsWith('call_')
              ? '$action ${switch (event) {
                  'call_started' => 'started',
                  'call_completed' => 'completed',
                  'call_cancelled' => 'cancelled',
                  _ => 'failed',
                }}'
              : scope == 'http'
              ? '$action ${event == 'request_started'
                    ? 'started'
                    : event == 'redirect'
                    ? 'redirected'
                    : problem
                    ? 'failed'
                    : 'completed'}'
              : _events['$scope.$event'] ?? action);
      final summary = [
        if (problem && reason != null && data['error'] == null) '$reason',
        if (fields['status'] != null) 'HTTP ${fields['status']}',
        if (fields['durationMs'] != null) '${fields['durationMs']} ms',
        if (fields['kind'] != null) '${fields['kind']}',
        if (fields['state'] != null && fields['state'] != reason)
          '${fields['state']}',
        if (fields['count'] != null) '${fields['count']} items',
        if (fields['dropped'] != null) '${fields['dropped']} records dropped',
        if (fields['page'] != null) 'Page ${fields['page']}',
        if (data['truncated'] == true) '[Content truncated]',
        if (data['message'] != null) '${data['message']}',
        if (data['error'] != null) '${data['error']}',
      ].join(' · ');
      final details = StringBuffer();
      for (final key in [
        'operation',
        'parent',
        'causeOperation',
        'reference',
      ]) {
        if (data[key] != null) details.writeln('$key: ${data[key]}');
      }
      details.writeln('Event: $scope.$event');
      if (data['truncated'] == true) {
        details.writeln('Content truncated: record size limit');
      }
      for (final field in fields.entries) {
        details.writeln('${field.key}: ${field.value}');
      }
      for (final key in [
        'errorType',
        'errorCode',
        'osErrorCode',
        'error',
        'sourceStack',
        'stack',
      ]) {
        if (data[key] != null) details.writeln('$key: ${data[key]}');
      }
      records.add(
        LogEntry(
          id: id,
          time: time,
          level: level,
          scope: scope,
          event: event,
          session: data['session'] as String,
          title: LogRedaction.text(title, limit: 256),
          summary: summary,
          details: details.toString().trimRight(),
          sourceId: data['sourceId'] as String?,
          sourceName: data['sourceName'] as String?,
          operation: data['operation'] as String?,
          parent: data['parent'] as String?,
          causeOperation: data['causeOperation'] as String?,
          contextOnly:
              scope == 'http' ||
              event == 'call_started' ||
              event == 'call_cancelled' ||
              event == 'script_message' ||
              level == LogLevel.debug ||
              (scope == 'download' && event == 'state_changed'),
        ),
      );
    } catch (_) {
      // Interrupted/unknown records must not hide usable history.
    }
  }
  final links = <String, String>{};
  String root(String key) {
    var current = key;
    while (links[current] != null && links[current] != current) {
      current = links[current]!;
    }
    var node = key;
    while (links[node] != null && links[node] != current) {
      final next = links[node]!;
      links[node] = current;
      node = next;
    }
    return current;
  }

  String key(LogEntry e, String op) => '${e.session}/$op';
  for (final e in records) {
    final op = e.operation;
    if (op == null) continue;
    for (final related in [e.parent, e.causeOperation]) {
      if (related == null) continue;
      final a = root(key(e, op));
      final b = root(key(e, related));
      if (a != b) links[b] = a;
    }
  }
  final groups = <String, List<LogEntry>>{};
  for (final e in records) {
    final group = e.operation == null ? e.id : root(key(e, e.operation!));
    (groups[group] ??= []).add(e);
  }
  final result = <LogEntry>[];
  for (final group in groups.values) {
    group.sort(_chronological);
    final problems = group.where((e) => e.isProblem).toList();
    final businessProblems = problems.where((e) => !e.contextOnly).toList();
    final candidates = businessProblems.isNotEmpty
        ? businessProblems
        : problems.isEmpty
        ? group
        : problems;
    final severity = candidates
        .map((e) => e.level.index)
        .reduce((a, b) => a > b ? a : b);
    // Prefer business context and never let a cleanup warning hide a failure.
    final primary = candidates.lastWhere((e) => e.level.index == severity);
    final level = group
        .map((e) => e.level)
        .reduce((a, b) => a.index > b.index ? a : b);
    result.add(
      LogEntry(
        id: group.first.id,
        time: group.last.time,
        level: level,
        scope: primary.scope,
        event: primary.event,
        session: primary.session,
        title: primary.heading,
        summary: primary.summary,
        details: '',
        sourceId:
            primary.sourceId ??
            group.map((e) => e.sourceId).nonNulls.firstOrNull,
        sourceName:
            primary.sourceName ??
            group.map((e) => e.sourceName).nonNulls.firstOrNull,
        contextOnly: group.every((e) => e.contextOnly),
        evidence: List.unmodifiable(group),
      ),
    );
  }
  result.sort((a, b) => -_chronological(a, b));
  return result;
}

int _chronological(LogEntry a, LogEntry b) {
  final time = a.time.compareTo(b.time);
  if (time != 0) return time;
  if (a.session == b.session) {
    // Sequence is numeric: record 10 must not sort before record 9.
    final aSequence = int.tryParse(a.id.split('-').last) ?? 0;
    final bSequence = int.tryParse(b.id.split('-').last) ?? 0;
    return aSequence.compareTo(bSequence);
  }
  return a.id.compareTo(b.id);
}
