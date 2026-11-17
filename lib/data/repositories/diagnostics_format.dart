import 'dart:convert';

import 'package:oho/data/services/logging/log.dart';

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
  'setLike': 'Update comic like',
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

const _actions = {
  'comic.load_details': 'Load comic details',
  'comic.load_recommendations': 'Load recommendations',
  'comic.refresh_information': 'Refresh comic information',
  'comic.load_cover': 'Load comic cover',
  'comic.load_thumbnail': 'Load comic thumbnail',
  'source.read_image': 'Load source image',
  'comic.load_chapter': 'Load chapter',
  'reading.page_load': 'Load reading image',
  'reading.progress_save': 'Save reading progress',
  'preferences.save': 'Save setting',
  'source.load': 'Load comic source',
  'source.install': 'Install comic source',
  'source.enable': 'Change comic source availability',
  'source.uninstall': 'Uninstall comic source',
  'source.setting_save': 'Save source setting',
  'backup.export': 'Export backup',
  'backup.inspect': 'Read backup',
  'backup.restore': 'Restore backup',
  'comic_export.export': 'Package comics',
  'comic_export.save': 'Export comics',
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
  'logging.storage_failed': 'Diagnostic storage unavailable',
  'logging.history_read_failed': 'Read diagnostic history failed',
  'app.environment': 'Application environment',
  'preferences.configuration': 'Loaded configuration',
};

/// Decodes legacy and current records, then links only explicit causal IDs.
/// No time-window or message matching: independent retries remain independent.
List<LogEntry> decodeDiagnostics(
  ({List<String> lines, bool debug}) input, {
  String? currentSession,
}) {
  final records = <LogEntry>[];
  final cutoff = DateTime.now().subtract(AppLog.retention);
  final seen = <String>{};
  for (final line in input.lines) {
    try {
      final data = jsonDecode(line) as Map<String, dynamic>;
      var level = LogLevel.values.byName(data['level'] as String);
      if (level == LogLevel.debug && !input.debug) continue;
      final time = DateTime.parse(data['time'] as String);
      if (time.isBefore(cutoff)) continue;
      final id = data['id'] as String;
      if (!seen.add(id)) continue;
      final scope = data['scope'] as String;
      final event = data['event'] as String;
      final fields = data['fields'] as Map? ?? const {};
      final method = fields['method'] is String
          ? fields['method'] as String
          : null;
      // Normalize retained records from builds predating the trace level.
      final routine =
          level.index < LogLevel.warning.index &&
          (event.endsWith('_cancelled') ||
              event.endsWith('_superseded') ||
              scope == 'http' ||
              scope == 'preferences' ||
              event == 'environment' ||
              event == 'configuration' ||
              event == 'script_message' ||
              scope == 'reading' &&
                  event.startsWith('progress_save') &&
                  event != 'progress_save_recovered' ||
              scope == 'download' && event == 'state_changed' ||
              scope == 'comic_cache' && event == 'cover_hit' ||
              scope == 'comic' &&
                  (event.startsWith('load_cover_') ||
                      event.startsWith('load_thumbnail_') ||
                      event == 'offline_chapter') ||
              scope == 'reading' && event.startsWith('page_load_') ||
              scope == 'download' && event.startsWith('page_read_') ||
              scope == 'source' &&
                  (event.startsWith('read_image_') ||
                      event.startsWith('call_') &&
                          (data['parent'] != null ||
                              {
                                'resolveCover',
                                'resolveImage',
                                'transformImage',
                                'onImageError',
                                'getThumbnails',
                                'getSettings',
                                'getListFilters',
                              }.contains(method))));
      if (data['contextOnly'] == true || routine) level = LogLevel.trace;
      final problem = level.index >= LogLevel.warning.index;
      final reason = data['errorCode'] ?? data['errorType'] ?? fields['state'];
      final suffix = RegExp(
        r'_(started|completed|failed|cancelled|superseded)$',
      );
      final businessAction =
          _actions['$scope.${event.replaceFirst(suffix, '')}'];
      final action = scope == 'http'
          ? '${method ?? 'HTTP'} request'
          : _methods[method] ??
                (scope == 'source' && method != null
                    ? 'Run $method'
                    : '$scope: ${event.replaceAll('_', ' ')}');
      final title =
          (data['title'] is String ? data['title'] as String : null) ??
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
                    : fields['state'] == 'cancelled'
                    ? 'cancelled'
                    : fields['state'] == 'timeout'
                    ? 'timed out'
                    : problem
                    ? 'failed'
                    : 'completed'}'
              : businessAction != null
              ? '$businessAction ${fields['state'] == 'partial' ? 'partially completed' : suffix.firstMatch(event)?.group(1) ?? ''}'
                    .trimRight()
              : _events['$scope.$event'] ?? action);
      final summary = [
        for (final key in [
          'comicTitle',
          'comicId',
          'chapterTitle',
          'chapterId',
          'taskId',
          'path',
          'query',
          'key',
        ])
          if (fields[key] != null) '$key: ${fields[key]}',
        if (scope == 'http' && fields['url'] != null) '${fields['url']}',
        if (problem && reason != null && data['error'] == null) '$reason',
        if (fields['status'] != null) 'HTTP ${fields['status']}',
        if (fields['durationMs'] != null) '${fields['durationMs']} ms',
        if (fields['bytes'] != null) '${fields['bytes']} bytes',
        if (fields['kind'] != null) '${fields['kind']}',
        if (fields['state'] != null && fields['state'] != reason)
          '${fields['state']}',
        if (fields['count'] != null) '${fields['count']} items',
        if (fields['dropped'] != null) '${fields['dropped']} records dropped',
        if (fields['page'] != null) 'Page ${fields['page']}',
        if (data['truncated'] == true) '[Content truncated]',
        if (fields['contextMayBeIncomplete'] == true)
          'Earlier diagnostic context may have expired',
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
      for (final key in ['sourceId', 'sourceName', 'title', 'message']) {
        if (data[key] != null) details.writeln('$key: ${data[key]}');
      }
      if (data['truncated'] == true) {
        details.writeln(
          'Evidence incomplete: inspect limit markers and retained byte ranges',
        );
      }
      for (final field in fields.entries) {
        details.writeln(
          '${field.key}: ${field.value is Map || field.value is List ? const JsonEncoder.withIndent('  ').convert(field.value) : field.value}',
        );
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
          title: title,
          raw: line,
          fields: Map<String, Object?>.from(fields),
          summary: summary,
          details: details.toString().trimRight(),
          sourceId: data['sourceId'] as String?,
          sourceName: data['sourceName'] as String?,
          operation: data['operation'] as String?,
          parent: data['parent'] as String?,
          causeOperation: data['causeOperation'] as String?,
        ),
      );
    } catch (_) {
      if (line.trim().isEmpty) continue;
      final id = 'unreadable-${records.length}';
      final reportedAt = DateTime.now();
      records.add(
        LogEntry(
          id: id,
          session: 'unknown',
          time: reportedAt,
          level: LogLevel.warning,
          scope: 'logging',
          event: 'record_unreadable',
          title: 'Incomplete or unreadable diagnostic record',
          summary: 'Original event time and outcome are unknown',
          details: line,
          raw: jsonEncode({
            'id': id,
            'session': 'unknown',
            'time': reportedAt.toUtc().toIso8601String(),
            'level': 'warning',
            'scope': 'logging',
            'event': 'record_unreadable',
            'originalLine': line,
            'timestampUnknown': true,
          }),
        ),
      );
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
    final ownKey = group.first.operation == null
        ? group.first.id
        : root(key(group.first, group.first.operation!));
    final visited = <String>{ownKey};
    final dependencies = <String>[ownKey];
    final supporting = <LogEntry>[];
    var missingSharedEvidence = false;
    for (var i = 0; i < dependencies.length; i++) {
      for (final record in groups[dependencies[i]] ?? const <LogEntry>[]) {
        if (record.fields['relatedUnavailable'] == true) {
          missingSharedEvidence = true;
        }
        final operation = record.fields['relatedOperation'];
        final session = record.fields['relatedSession'];
        if (operation is! String || session is! String) continue;
        final related = root('$session/$operation');
        if (!visited.add(related)) continue;
        final owner = groups[related];
        if (owner == null) {
          missingSharedEvidence = true;
        } else {
          supporting.addAll(owner);
          dependencies.add(related);
        }
      }
    }
    supporting.sort(_chronological);
    final problems = group.where((e) => e.isProblem).toList();
    final operationParents = {
      for (final e in group)
        if (e.operation != null && e.parent != null) e.operation!: e.parent!,
    };
    final rootEvents = group
        .where(
          (e) =>
              e.operation != null && !operationParents.containsKey(e.operation),
        )
        .toList();
    final terminals = rootEvents
        .where(
          (e) =>
              e.event.endsWith('_completed') ||
              e.event.endsWith('_cancelled') ||
              e.event.endsWith('_superseded') ||
              e.event.endsWith('_failed') ||
              e.event == 'request_finished' ||
              {'completed', 'failed', 'cancelled'}.contains(e.event),
        )
        .toList();
    final candidates = terminals.isNotEmpty
        ? terminals
        : problems.isEmpty
        ? group.where((e) => e.level.index >= LogLevel.info.index).toList()
        : problems;
    if (candidates.isEmpty) candidates.addAll(group);
    final severity = candidates
        .map((e) => e.level.index)
        .reduce((a, b) => a > b ? a : b);
    // Prefer business context and never let a cleanup warning hide a failure.
    final lastTerminal = terminals.lastOrNull;
    // A recovery notice is the meaningful outcome of an otherwise quiet save.
    final recovery = rootEvents
        .where((e) => e.event == 'progress_save_recovered')
        .lastOrNull;
    final resolved =
        lastTerminal != null &&
        (lastTerminal.event.endsWith('_completed') ||
            lastTerminal.event.endsWith('_cancelled') ||
            lastTerminal.event.endsWith('_superseded') ||
            {'completed', 'cancelled'}.contains(lastTerminal.event));
    final unfinished =
        rootEvents.any(
          (e) => e.event.endsWith('_started') || e.event == 'started',
        ) &&
        terminals.isEmpty;
    final primary = unfinished
        ? rootEvents.firstWhere(
            (e) => e.event.endsWith('_started') || e.event == 'started',
          )
        : resolved
        ? recovery ?? lastTerminal
        : candidates.lastWhere((e) => e.level.index == severity);
    final level = unfinished && problems.isNotEmpty
        ? LogLevel.warning
        : primary.level;
    final inProgress =
        unfinished &&
        primary.session == currentSession &&
        !records.any(
          (e) => e.session == currentSession && e.event == 'logging_stopped',
        );
    final identity = <String, Object?>{};
    for (final e in group) {
      for (final key in [
        'comicTitle',
        'comicId',
        'chapterTitle',
        'chapterId',
        'taskId',
        'path',
      ]) {
        if (e.fields[key] != null) identity[key] = e.fields[key];
      }
    }
    final summary = [
      for (final entry in identity.entries)
        if (!primary.summary.contains('${entry.value}'))
          '${entry.key}: ${entry.value}',
      if (primary.summary.isNotEmpty) primary.summary,
      if (group.where((e) => e.event == 'request_started').isNotEmpty)
        '${group.where((e) => e.event == 'request_started').length} requests',
      if (group.any((e) => e.fields['cacheHit'] == true)) 'Cache hit',
      if (supporting.isNotEmpty) 'Includes shared work evidence',
      if (missingSharedEvidence) 'Shared work evidence is unavailable',
      if (group.any((e) => e.fields['attribution'] != null))
        'Request has no source-call context',
      if (group.any(
        (e) =>
            e.scope == 'http' && e.event == 'request_finished' && e.isProblem,
      ))
        '${group.where((e) => e.scope == 'http' && e.event == 'request_finished' && e.isProblem).length} unsuccessful requests',
      if (group.any((e) => e.summary.contains('[Content truncated]')) &&
          !primary.summary.contains('[Content truncated]'))
        '[Content truncated]',
      if (unfinished)
        inProgress
            ? 'Operation is still running'
            : 'No completion recorded; result unknown',
    ].join(' · ');
    result.add(
      LogEntry(
        id: group.first.id,
        time: group.last.time,
        level: level,
        scope: primary.scope,
        event: primary.event,
        session: primary.session,
        title: unfinished
            ? '${primary.heading.replaceFirst(RegExp(r' started$'), '')} · ${inProgress ? 'In progress' : 'Result unknown'}'
            : primary.heading,
        summary: summary,
        operation: primary.operation,
        fields: identity,
        details: '',
        sourceId:
            primary.sourceId ??
            group.map((e) => e.sourceId).nonNulls.firstOrNull,
        sourceName:
            primary.sourceName ??
            group.map((e) => e.sourceName).nonNulls.firstOrNull,
        evidence: List.unmodifiable(group),
        supportingEvidence: List.unmodifiable(supporting),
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
