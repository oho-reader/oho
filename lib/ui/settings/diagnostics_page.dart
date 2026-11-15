import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/ui/settings/diagnostics_view_model.dart';
import 'package:path/path.dart' as p;

class DiagnosticsPage extends ConsumerStatefulWidget {
  const DiagnosticsPage({super.key, required this.log});
  final AppLog log;

  @override
  ConsumerState<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends ConsumerState<DiagnosticsPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _searchTimer;
  bool _searching = false;
  bool _busy = false;

  DiagnosticsViewModel get _model =>
      ref.read(diagnosticsViewModelProvider(widget.log));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final model = _model;
    model.holdUpdates = _scroll.hasClients && _scroll.offset > 48;
    if (!model.holdUpdates && model.hasNewRecords) {
      unawaited(model.showNewRecords());
    }
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching) {
      _searchTimer?.cancel();
      _search.clear();
      _model.setFilter(query: '');
    }
  }

  Future<void> _refresh() async {
    final model = _model;
    await model.refresh();
    if (!mounted) return;
    if (model.error != null) {
      _message(context, model.error!);
    } else if (!model.storageAvailable) {
      _message(context, '本地日志存储不可用，当前显示可读取的历史与近期内存日志。');
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _clear() async {
    final confirmed = await showConfirmationDialog(
      context,
      title: '清空日志？',
      confirmLabel: '清空',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _model.clear();
      if (mounted) _message(context, '日志已清空');
    } catch (error, stack) {
      widget.log.record(
        LogLevel.warning,
        'logging',
        'clear_failed',
        error: error,
        stack: stack,
      );
      if (mounted) _message(context, '无法清空日志，请检查存储空间后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(bool filtered) async {
    setState(() => _busy = true);
    try {
      await _saveLogs(
        context,
        _model.repository,
        filter: filtered ? _model.filter : null,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _filters(DiagnosticsViewModel model) async {
    final levels = {...model.filter.levels};
    final scopes = {...model.filter.scopes};
    final sources = {...model.filter.sources};
    final availableScopes = model.scopes.toList()..sort();
    final availableSources = model.sources.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    final result = await showModalBottomSheet<LogFilter>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.8,
          child: StatefulBuilder(
            builder: (context, update) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '过滤日志',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      const Text('级别'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final level in model.levels)
                            FilterChip(
                              label: Text(level.name),
                              selected: levels.contains(level),
                              onSelected: (selected) => update(
                                () => selected
                                    ? levels.add(level)
                                    : levels.remove(level),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text('分类'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final scope in availableScopes)
                            FilterChip(
                              label: Text(scope),
                              selected: scopes.contains(scope),
                              onSelected: (selected) => update(
                                () => selected
                                    ? scopes.add(scope)
                                    : scopes.remove(scope),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text('漫画源'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final source in availableSources)
                            FilterChip(
                              label: Text(source.value),
                              selected: sources.contains(source.key),
                              onSelected: (selected) => update(
                                () => selected
                                    ? sources.add(source.key)
                                    : sources.remove(source.key),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () => update(() {
                          levels.clear();
                          scopes.clear();
                          sources.clear();
                        }),
                        child: const Text('重置筛选'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.pop(
                          context,
                          LogFilter(
                            levels: levels,
                            scopes: scopes,
                            sources: sources,
                          ),
                        ),
                        child: const Text('应用'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      model.setFilter(
        levels: result.levels,
        scopes: result.scopes,
        sources: result.sources,
      );
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(diagnosticsViewModelProvider(widget.log));
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final filterCount =
            model.filter.levels.length +
            model.filter.scopes.length +
            model.filter.sources.length;
        return Scaffold(
          appBar: AppBar(
            title: _searching
                ? TextField(
                    controller: _search,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '搜索日志',
                      border: InputBorder.none,
                    ),
                    onChanged: (query) {
                      _searchTimer?.cancel();
                      _searchTimer = Timer(
                        const Duration(milliseconds: 250),
                        () => model.setFilter(query: query),
                      );
                    },
                  )
                : const Text('日志'),
            bottom: _busy
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(4),
                    child: LinearProgressIndicator(),
                  )
                : null,
            actions: [
              IconButton(
                tooltip: _searching ? '关闭搜索' : '搜索日志',
                icon: Icon(_searching ? Icons.close : Icons.search),
                onPressed: _toggleSearch,
              ),
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh),
                onPressed: _busy ? null : _refresh,
              ),
              IconButton(
                tooltip: '过滤日志',
                icon: Badge(
                  isLabelVisible: filterCount > 0,
                  label: Text('$filterCount'),
                  child: const Icon(Icons.filter_list),
                ),
                onPressed: () => _filters(model),
              ),
              PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (action) {
                  switch (action) {
                    case 'all':
                      unawaited(_export(false));
                    case 'filtered':
                      unawaited(_export(true));
                    case 'clear':
                      unawaited(_clear());
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'all', child: Text('导出全部日志')),
                  PopupMenuItem(value: 'filtered', child: Text('导出当前筛选结果')),
                  PopupMenuItem(
                    value: 'clear',
                    child: DestructiveMenuLabel('清空全部日志'),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Text(
                  model.storageAvailable
                      ? 'Newest first · Up to 7 days / 10 MiB; older history may be removed.'
                      : 'Storage unavailable. Recent memory history may be incomplete.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  FilterChip(
                    label: const Text('Problems only'),
                    selected: model.filter.problemsOnly,
                    onSelected: (value) => model.setFilter(problemsOnly: value),
                  ),
                  FilterChip(
                    label: const Text('Technical records'),
                    selected: model.filter.includeContext,
                    onSelected: (value) =>
                        model.setFilter(includeContext: value),
                  ),
                  if (model.hasNewRecords)
                    TextButton(
                      onPressed: () async {
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        await model.showNewRecords();
                      },
                      child: const Text('Show new records'),
                    ),
                ],
              ),
              Expanded(
                child: model.loading
                    ? const Center(child: CircularProgressIndicator())
                    : model.visible.isEmpty
                    ? Center(
                        child: Text(
                          model.error ??
                              (model.entries.isEmpty ? '暂无日志' : '没有符合条件的日志'),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        itemCount: model.visible.length,
                        findChildIndexCallback: (key) {
                          final index = model.visible.indexWhere(
                            (entry) => ValueKey(entry.id) == key,
                          );
                          return index < 0 ? null : index;
                        },
                        itemBuilder: (context, index) => _LogTile(
                          key: ValueKey(model.visible[index].id),
                          entry: model.visible[index],
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LogTile extends StatefulWidget {
  const _LogTile({super.key, required this.entry});
  final LogEntry entry;
  @override
  State<_LogTile> createState() => _LogTileState();
}

class _LogTileState extends State<_LogTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final color = switch (entry.level) {
      LogLevel.error => Theme.of(context).colorScheme.error,
      LogLevel.warning => Colors.orange,
      LogLevel.info => Theme.of(context).colorScheme.primary,
      LogLevel.debug => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                entry.level.name,
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
              Text(entry.scope),
              if (entry.sourceId != null)
                Text(entry.sourceName ?? entry.sourceId!),
              Text(
                entry.time.toLocal().toIso8601String().replaceFirst('T', ' '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(entry.heading, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          if (_expanded)
            SelectableText(
              entry.text,
              style: const TextStyle(fontFamily: 'monospace'),
            )
          else
            Text(
              entry.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          Row(
            children: [
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? '收起' : '展开'),
              ),
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('复制'),
                onPressed: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: entry.text));
                    if (context.mounted) _message(context, '日志已复制');
                  } catch (_) {
                    if (context.mounted) _message(context, '无法复制日志');
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void _message(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

Future<void> _saveLogs(
  BuildContext context,
  DiagnosticsRepository repository, {
  LogFilter? filter,
}) async {
  try {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Export diagnostic logs?',
      message: 'Logs are redacted but may contain source names, URL paths and error details. Review before sharing.',
      confirmLabel: 'Export',
    );
    if (confirmed != true) return;
    final file = await repository.export(filter: filter);
    final bytes = await file.readAsBytes();
    if (!context.mounted) return;
    final saved = await FilePicker.saveFile(
      fileName: p.basename(file.path),
      bytes: bytes,
      mimeType: 'text/plain',
      dialogTitle: '保存诊断日志',
    );
    if (saved != null && context.mounted) _message(context, '日志已保存');
  } catch (error, stack) {
    repository.log.record(
      LogLevel.warning,
      'logging',
      'export_failed',
      error: error,
      stack: stack,
    );
    if (context.mounted) _message(context, '无法保存日志，请检查存储空间后重试');
  }
}

/// Also works on the bootstrap failure screen without a ProviderScope/database.
class ExportLogsButton extends StatefulWidget {
  const ExportLogsButton({super.key, required this.log});
  final AppLog log;
  @override
  State<ExportLogsButton> createState() => _ExportLogsButtonState();
}

class _ExportLogsButtonState extends State<ExportLogsButton> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _busy
        ? null
        : () async {
            setState(() => _busy = true);
            try {
              await _saveLogs(context, DiagnosticsRepository(widget.log));
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
    icon: const Icon(Icons.save_alt),
    label: Text(_busy ? '正在导出…' : '导出日志'),
  );
}
