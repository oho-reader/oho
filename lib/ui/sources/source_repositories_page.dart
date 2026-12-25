import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/remote_source_repository.dart';
import 'package:oho/domain/remote_source.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';

class SourceRepositoriesPage extends ConsumerStatefulWidget {
  const SourceRepositoriesPage({super.key});

  @override
  ConsumerState<SourceRepositoriesPage> createState() =>
      _SourceRepositoriesPageState();
}

class _SourceRepositoriesPageState
    extends ConsumerState<SourceRepositoriesPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final remote = ref.read(remoteSourceRepositoryProvider);
      if (remote != null &&
          remote.repositories.isNotEmpty &&
          remote.indexes.isEmpty) {
        remote.refreshAll();
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final log = ref.read(appLogProvider);
    try {
      await action();
    } catch (error, stack) {
      log.error(
        'source',
        'Manage source repository failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addRepository(RemoteSourceRepository remote) async {
    final controller = TextEditingController();
    final rawUrl = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加漫画源仓库'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '仓库 index.json 地址',
            hintText: 'https://.../index.json',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('验证'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (rawUrl == null || rawUrl.isEmpty || !mounted) return;

    await _run(() async {
      final preview = await remote.previewRepository(rawUrl);
      if (!mounted) return;
      final summary = [
        preview.name,
        if (preview.description != null) preview.description!,
        '共 ${preview.sources.length} 个漫画源',
      ].join('\n');
      final confirmed = await showConfirmationDialog(
        context,
        title: '确认添加仓库？',
        message: summary,
      );
      if (confirmed != true) return;
      await remote.addRepository(preview);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已添加仓库 ${preview.name}')));
      }
    });
  }

  Future<void> _removeRepository(
    RemoteSourceRepository remote,
    SourceRepositoryConfig config,
  ) => _run(() async {
    final confirmed = await showConfirmationDialog(
      context,
      title: '移除漫画源仓库？',
      message: '${config.name}\n${config.url}',
    );
    if (confirmed != true) return;
    await remote.removeRepository(config.url);
  });

  Future<void> _installOrUpdate(
    RemoteSourceRepository remote,
    RemoteSourceEntry entry,
    String repoName,
  ) => _run(() async {
    final status = remote.statusOf(entry);
    if (status == RemoteSourceStatus.incompatible) return;

    final sameOriginUpdate = remote.isSameOriginUpdate(entry);
    final replace = status != RemoteSourceStatus.notInstalled;
    if (!sameOriginUpdate) {
      final title = replace ? '替换漫画源？' : '安装漫画源？';
      final message = [
        '${entry.name} · ${entry.version}',
        if (entry.description != null) entry.description!,
        '来源：$repoName',
      ].join('\n');
      final confirmed = await showConfirmationDialog(
        context,
        title: title,
        message: message,
      );
      if (confirmed != true) return;
    }

    await remote.installEntry(entry, replace: replace);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sameOriginUpdate
                ? '已更新 ${entry.name} 至 ${entry.version}'
                : '已安装 ${entry.name} ${entry.version}',
          ),
        ),
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(remoteSourceRepositoryProvider);
    final catalog = ref.watch(sourceRepositoryProvider);
    final listenable = remote == null || catalog == null
        ? remote
        : Listenable.merge([remote, catalog.registry]);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('漫画源仓库'),
          actions: [
            if (remote != null)
              IconButton(
                tooltip: '刷新全部',
                onPressed: _busy || remote.repositories.isEmpty
                    ? null
                    : () => _run(remote.refreshAll),
                icon: const Icon(Icons.refresh),
              ),
            if (remote != null)
              IconButton(
                tooltip: '添加仓库',
                onPressed: _busy ? null : () => _addRepository(remote),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        body: remote == null || listenable == null
            ? const Center(child: Text('漫画源仓库尚未初始化'))
            : ListenableBuilder(
                listenable: listenable,
                builder: (context, _) {
                  final repos = remote.repositories;
                  return LoadingOverlay(
                    loading: _busy || remote.checking,
                    child: repos.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('尚未添加任何漫画源仓库'),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _addRepository(remote),
                                    icon: const Icon(Icons.add),
                                    label: const Text('添加仓库 URL'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: EdgeInsets.fromLTRB(
                              12,
                              8,
                              12,
                              MediaQuery.paddingOf(context).bottom + 16,
                            ),
                            itemCount: repos.length,
                            itemBuilder: (context, index) {
                              final config = repos[index];
                              final repoIndex = remote.indexes[config.url];
                              final error = remote.errors[config.url];
                              return _RepositoryCard(
                                config: config,
                                index: repoIndex,
                                error: error,
                                busy: _busy,
                                statusOf: remote.statusOf,
                                onRefresh: () =>
                                    _run(() => remote.refresh(config.url)),
                                onRemove: () =>
                                    _removeRepository(remote, config),
                                onInstall: (entry) => _installOrUpdate(
                                  remote,
                                  entry,
                                  config.name,
                                ),
                              );
                            },
                          ),
                  );
                },
              ),
      ),
    );
  }
}

class _RepositoryCard extends StatelessWidget {
  const _RepositoryCard({
    required this.config,
    required this.index,
    required this.error,
    required this.busy,
    required this.statusOf,
    required this.onRefresh,
    required this.onRemove,
    required this.onInstall,
  });

  final SourceRepositoryConfig config;
  final RemoteSourceIndex? index;
  final String? error;
  final bool busy;
  final RemoteSourceStatus Function(RemoteSourceEntry) statusOf;
  final VoidCallback onRefresh;
  final VoidCallback onRemove;
  final ValueChanged<RemoteSourceEntry> onInstall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = index?.sources ?? const <RemoteSourceEntry>[];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(config.name),
            subtitle: Text(
              config.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '刷新',
                  onPressed: busy ? null : onRefresh,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: '移除仓库',
                  onPressed: busy ? null : onRemove,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                '加载失败：$error',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          if (index == null && error == null)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text('点击刷新加载仓库列表'),
            ),
          for (final entry in entries) ...[
            const Divider(height: 1),
            _RemoteSourceTile(
              entry: entry,
              status: statusOf(entry),
              busy: busy,
              onPressed: () => onInstall(entry),
            ),
          ],
        ],
      ),
    );
  }
}

class _RemoteSourceTile extends StatelessWidget {
  const _RemoteSourceTile({
    required this.entry,
    required this.status,
    required this.busy,
    required this.onPressed,
  });

  final RemoteSourceEntry entry;
  final RemoteSourceStatus status;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final incompatible = status == RemoteSourceStatus.incompatible;
    final subtitleParts = [
      'v${entry.version}',
      if (entry.author != null) entry.author!,
      if (entry.description != null) entry.description!,
    ];
    return ListTile(
      enabled: !incompatible,
      title: Text(entry.name),
      subtitle: Text(
        subtitleParts.join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: switch (status) {
        RemoteSourceStatus.incompatible => Text(
          '需更新 App',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.disabledColor,
          ),
        ),
        RemoteSourceStatus.updatable => FilledButton(
          onPressed: busy ? null : onPressed,
          child: const Text('更新'),
        ),
        RemoteSourceStatus.installed => OutlinedButton(
          onPressed: busy ? null : onPressed,
          child: const Text('已安装'),
        ),
        RemoteSourceStatus.notInstalled => FilledButton.tonal(
          onPressed: busy ? null : onPressed,
          child: const Text('安装'),
        ),
      },
    );
  }
}
