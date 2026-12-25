import 'package:oho/ui/sources/sources_view_model.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/reorderable_item.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/remote_source.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/sources/source_repositories_page.dart';
import 'package:oho/ui/sources/source_settings.dart';

class SourcesPage extends ConsumerStatefulWidget {
  const SourcesPage({super.key});
  @override
  ConsumerState<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends ConsumerState<SourcesPage> {
  bool _busy = false;
  bool _loading = false;
  List<String>? _pendingOrder;
  final _expanded = <String>{};
  final _settingsBusy = <String>{};
  bool get _locked => _busy || _settingsBusy.isNotEmpty;

  Future<void> _run(
    Future<void> Function() action, {
    bool showLoading = true,
  }) async {
    if (_locked) return;
    setState(() {
      _busy = true;
      _loading = showLoading;
    });
    final log = ref.read(appLogProvider);
    try {
      await action();
    } catch (error, stack) {
      log.error(
        'source',
        'Manage comic source failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _loading = false;
        });
      }
    }
  }

  Future<void> _reorder(List<String> ids) => _run(() async {
    setState(() => _pendingOrder = ids);
    try {
      await ref.read(sourcesViewModelProvider).reorder(ids);
    } finally {
      if (mounted) setState(() => _pendingOrder = null);
    }
  }, showLoading: false);

  Future<void> _import(SourceRepository catalog) => _run(() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['js'],
    );
    if (file == null) return;
    final candidate = await ref
        .read(sourcesViewModelProvider)
        .prepareImport(file.name, file.readAsByteStream());
    if (!mounted) return;
    final replace = catalog.installed.any(
      (source) => source.manifest.id == candidate.manifest.id,
    );
    final manifest = candidate.manifest;
    if (await showConfirmationDialog(
          context,
          title: replace ? '替换漫画源？' : '安装漫画源？',
          message: '${manifest.name} · ${manifest.version}',
        ) !=
        true) {
      return;
    }
    await ref
        .read(sourcesViewModelProvider)
        .install(candidate, replace: replace);
    if (mounted) setState(() => _expanded.remove(manifest.id));
  });

  Future<void> _remove(SourceRepository catalog, InstalledSource source) =>
      _run(() async {
        if (await showConfirmationDialog(
              context,
              title: '移除漫画源？',
              message: source.manifest.name,
            ) !=
            true) {
          return;
        }
        await ref.read(sourcesViewModelProvider).remove(source.manifest.id);
        if (mounted) setState(() => _expanded.remove(source.manifest.id));
      });

  Future<void> _checkUpdates() => _run(() async {
    await ref.read(sourcesViewModelProvider).checkForUpdates();
    if (!mounted) return;
    final count = ref.read(sourcesViewModelProvider).availableUpdates().length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(count > 0 ? '发现 $count 个漫画源可更新' : '所有已关联漫画源均为最新版本'),
      ),
    );
  });

  Future<void> _updateSource(String id) => _run(() async {
    await ref.read(sourcesViewModelProvider).updateSource(id);
    if (mounted) {
      setState(() => _expanded.remove(id));
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('漫画源已更新')));
    }
  });

  Future<void> _updateAll() => _run(() async {
    final count = await ref.read(sourcesViewModelProvider).updateAll();
    if (mounted) {
      setState(() => _expanded.clear());
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已更新 $count 个漫画源')));
    }
  });

  void _openRepositories() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SourceRepositoriesPage()),
    );
  }

  Widget _sourceSection(
    SourceRepository catalog,
    InstalledSource source,
    int index,
    RemoteSourceEntry? availableUpdate,
  ) {
    final id = source.manifest.id;
    final expanded = source.enabled && _expanded.contains(id);
    return ReorderablePressFeedback(
      key: ValueKey(id),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SourceHeader(
            source: source,
            availableUpdate: availableUpdate,
            expanded: expanded,
            locked: _locked,
            index: index,
            onExpand: () => setState(() {
              if (!_expanded.add(id)) _expanded.remove(id);
            }),
            onUpdate: availableUpdate == null ? null : () => _updateSource(id),
            onToggleEnabled: () => _run(() async {
              await ref
                  .read(sourcesViewModelProvider)
                  .setEnabled(id, !source.enabled);
              if (mounted && source.enabled) {
                setState(() => _expanded.remove(id));
              }
            }),
            onRemove: () => _remove(catalog, source),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            SourceSettings(
              log: ref.read(appLogProvider),
              catalog: catalog,
              sourceId: id,
              enabled: !_locked,
              onBusyChanged: (busy) {
                if (!mounted) return;
                setState(() {
                  if (busy) {
                    _settingsBusy.add(id);
                  } else {
                    _settingsBusy.remove(id);
                  }
                });
              },
            ),
          ],
          const Divider(height: 1),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(sourceRepositoryProvider);
    final remoteCatalog = ref.watch(remoteSourceRepositoryProvider);
    final listenable = remoteCatalog == null || catalog == null
        ? catalog?.registry
        : Listenable.merge([catalog.registry, remoteCatalog]);
    return PopScope(
      canPop: !_locked,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('漫画源'),
          actions: [
            if (remoteCatalog != null)
              ListenableBuilder(
                listenable: remoteCatalog,
                builder: (context, _) {
                  if (remoteCatalog.repositories.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return IconButton(
                    tooltip: '检查更新',
                    onPressed: _locked ? null : _checkUpdates,
                    icon: const Icon(Icons.refresh),
                  );
                },
              ),
            if (remoteCatalog != null)
              IconButton(
                tooltip: '漫画源仓库',
                onPressed: _locked ? null : _openRepositories,
                icon: const Icon(Icons.cloud_download_outlined),
              ),
            IconButton(
              tooltip: '导入 .js',
              onPressed: _locked || catalog == null
                  ? null
                  : () => _import(catalog),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        body: catalog == null || listenable == null
            ? const Center(child: Text('漫画源尚未初始化'))
            : ListenableBuilder(
                listenable: listenable,
                builder: (context, _) {
                  final sources = catalog.installed.toList();
                  final updates = remoteCatalog?.availableUpdates() ?? const {};
                  final pendingOrder = _pendingOrder;
                  if (pendingOrder != null) {
                    final positions = {
                      for (final (index, id) in pendingOrder.indexed) id: index,
                    };
                    sources.sort(
                      (a, b) => (positions[a.manifest.id] ?? positions.length)
                          .compareTo(
                            positions[b.manifest.id] ?? positions.length,
                          ),
                    );
                  }
                  return LoadingOverlay(
                    loading: _loading,
                    child: Column(
                      children: [
                        if (updates.isNotEmpty)
                          Material(
                            color: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '有 ${updates.length} 个漫画源可更新',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                  ),
                                  FilledButton.tonal(
                                    onPressed: _locked ? null : _updateAll,
                                    child: const Text('全部更新'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Expanded(
                          child: sources.isEmpty
                              ? const SizedBox.expand()
                              : ReorderableListView(
                                  padding: EdgeInsets.fromLTRB(
                                    8,
                                    0,
                                    8,
                                    MediaQuery.paddingOf(context).bottom + 16,
                                  ),
                                  buildDefaultDragHandles: false,
                                  proxyDecorator: buildReorderProxy,
                                  onReorderStart: reorderStarted,
                                  onReorderItem: (oldIndex, newIndex) {
                                    if (_locked) return;
                                    final ids = sources
                                        .map((s) => s.manifest.id)
                                        .toList();
                                    ids.insert(
                                      newIndex,
                                      ids.removeAt(oldIndex),
                                    );
                                    _reorder(ids);
                                  },
                                  children: [
                                    for (final (index, source)
                                        in sources.indexed)
                                      _sourceSection(
                                        catalog,
                                        source,
                                        index,
                                        updates[source.manifest.id],
                                      ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _SourceHeader extends StatelessWidget {
  const _SourceHeader({
    required this.source,
    required this.availableUpdate,
    required this.expanded,
    required this.locked,
    required this.index,
    required this.onExpand,
    required this.onUpdate,
    required this.onToggleEnabled,
    required this.onRemove,
  });

  final InstalledSource source;
  final RemoteSourceEntry? availableUpdate;
  final bool expanded;
  final bool locked;
  final int index;
  final VoidCallback onExpand;
  final VoidCallback? onUpdate;
  final VoidCallback onToggleEnabled;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = source.enabled ? null : theme.disabledColor;
    return Semantics(
      expanded: expanded,
      child: InkWell(
        onTap: locked || !source.enabled ? null : onExpand,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        child: Row(
          children: [
            Expanded(
              child: ReorderablePressRegion(
                index: index,
                enabled: !locked,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 20,
                    horizontal: 4,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: color,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              source.manifest.name,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: color,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                source.manifest.version,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: color,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (availableUpdate != null)
              IconButton(
                tooltip: '更新至 ${availableUpdate!.version}',
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 48,
                ),
                onPressed: locked ? null : onUpdate,
                icon: Icon(
                  Icons.system_update_alt,
                  color: theme.colorScheme.primary,
                ),
              ),
            ReorderablePressRegion(
              index: index,
              enabled: !locked,
              child: const SizedBox(
                width: 40,
                height: 48,
                child: ReorderDragHandle(),
              ),
            ),
            IconButton(
              tooltip: source.enabled ? '禁用' : '启用',
              constraints: const BoxConstraints.tightFor(width: 40, height: 48),
              onPressed: locked ? null : onToggleEnabled,
              icon: Icon(
                source.enabled
                    ? Icons.power_settings_new
                    : Icons.power_off_outlined,
              ),
            ),
            IconButton(
              tooltip: '移除',
              constraints: const BoxConstraints.tightFor(width: 40, height: 48),
              onPressed: locked ? null : onRemove,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}
