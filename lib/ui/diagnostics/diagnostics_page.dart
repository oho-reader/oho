import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/ui/diagnostics/diagnostics_view_model.dart';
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
      widget.log.warning(
        'logging',
        'Clear diagnostic logs failed',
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

  Future<void> _filters(
    DiagnosticsViewModel model,
    Map<String, String> sourceNames,
  ) async {
    final levels = {...model.filter.levels};
    final tags = {...model.filter.tags};
    final sources = {...model.filter.sources};
    final availableTags = model.tags.toList()..sort();
    final availableSources = model.sourceIds.toList()
      ..sort((a, b) {
        if (a.isEmpty) return -1;
        if (b.isEmpty) return 1;
        return (sourceNames[a] ?? a).compareTo(sourceNames[b] ?? b);
      });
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
                      const Text('模块'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final tag in availableTags)
                            FilterChip(
                              label: Text(tag),
                              selected: tags.contains(tag),
                              onSelected: (selected) => update(
                                () =>
                                    selected ? tags.add(tag) : tags.remove(tag),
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
                          for (final id in availableSources)
                            FilterChip(
                              label: Text(
                                id.isEmpty
                                    ? '应用（无漫画源）'
                                    : sourceNames[id] != null
                                    ? '${sourceNames[id]} ($id)'
                                    : id,
                              ),
                              selected: sources.contains(id),
                              onSelected: (selected) => update(
                                () => selected
                                    ? sources.add(id)
                                    : sources.remove(id),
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
                          levels
                            ..clear()
                            ..addAll(LogFilter.defaultLevels);
                          tags.clear();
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
                            tags: tags,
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
        tags: result.tags,
        sources: result.sources,
      );
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(diagnosticsViewModelProvider(widget.log));
    final sourceNames = ref.watch(sourceNamesProvider);
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final defaultLevels =
            model.filter.levels.length == LogFilter.defaultLevels.length &&
            model.filter.levels.containsAll(LogFilter.defaultLevels);
        final filterCount =
            (defaultLevels ? 0 : 1) +
            model.filter.tags.length +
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
                onPressed: () => _filters(model, sourceNames),
              ),
              PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (action) {
                  switch (action) {
                    case 'verbose':
                      model.setVerbose(!model.verbose);
                    case 'all':
                      unawaited(_export(false));
                    case 'filtered':
                      unawaited(_export(true));
                    case 'clear':
                      unawaited(_clear());
                  }
                },
                itemBuilder: (_) => [
                  CheckedPopupMenuItem<String>(
                    value: 'verbose',
                    checked: model.verbose,
                    child: const Text('详细日志 (Verbose)'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'all', child: Text('导出全部日志')),
                  const PopupMenuItem(
                    value: 'filtered',
                    child: Text('导出当前筛选结果'),
                  ),
                  const PopupMenuItem(
                    value: 'clear',
                    child: DestructiveMenuLabel('清空全部日志'),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              if (model.verbose)
                Material(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '详细日志已开启（仅本次会话有效）',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSecondaryContainer,
                                ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => model.setVerbose(false),
                          child: const Text('关闭'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (model.hasNewRecords)
                TextButton(
                  onPressed: () async {
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    await model.showNewRecords();
                  },
                  child: const Text('Show new records'),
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

  Future<void> _copy(BuildContext context, LogEntry entry) async {
    try {
      await Clipboard.setData(ClipboardData(text: entry.text));
      if (context.mounted) _message(context, '日志已复制');
    } catch (_) {
      if (context.mounted) _message(context, '无法复制日志');
    }
  }

  static String _compactTime(DateTime time) {
    final local = time.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      final ms = local.millisecond.toString().padLeft(3, '0');
      return '$hh:$mm:$ss.$ms';
    }
    final mo = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$mo-$d $hh:$mm:$ss';
  }

  static String _uiDetailsText(LogEntry entry) => entry.detailsText
      .split('\n')
      .map((line) => line.startsWith('  ') ? line.substring(2) : line)
      .join('\n');

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final scheme = Theme.of(context).colorScheme;
    final levelColor = switch (entry.level) {
      LogLevel.error => scheme.error,
      LogLevel.warning => Colors.orange,
      LogLevel.info => scheme.primary,
      LogLevel.debug => scheme.onSurfaceVariant,
    };

    final headerRow = Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Text(
                entry.levelLabel,
                style: TextStyle(
                  color: levelColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  entry.scopeLabel,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _compactTime(entry.time),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (entry.hasDetails)
          Icon(
            _expanded ? Icons.expand_less : Icons.expand_more,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        IconButton(
          icon: const Icon(Icons.copy, size: 16),
          tooltip: '复制',
          visualDensity: VisualDensity.compact,
          onPressed: () => _copy(context, entry),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        if (!_expanded)
          InkWell(
            onTap: () => setState(() => _expanded = true),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  headerRow,
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      entry.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (entry.error != null) ...[
                    const SizedBox(height: 2),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        entry.error!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => setState(() => _expanded = false),
                  child: headerRow,
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SelectableText(entry.message),
                ),
                if (entry.hasDetails) ...[
                  const SizedBox(height: 8),
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      _uiDetailsText(entry),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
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
    repository.log.warning(
      'logging',
      'Export diagnostic logs failed',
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
