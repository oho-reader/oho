import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/source/catalog.dart';
import 'source_settings_page.dart';

class SourcesPage extends ConsumerStatefulWidget {
  const SourcesPage({super.key});
  @override
  ConsumerState<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends ConsumerState<SourcesPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _import(SourceService catalog) => _run(() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['js'],
    );
    if (file == null) return;
    final candidate = await SourceImport.read(
      file.name,
      file.readAsByteStream(),
    );
    if (!mounted) return;
    final existing = catalog.installed.where(
      (source) => source.manifest.id == candidate.manifest.id,
    );
    final replace = existing.isNotEmpty;
    final manifest = candidate.manifest;
    if (!await _confirm(
      replace ? '替换漫画源？' : '安装漫画源？',
      '${manifest.name}\n${manifest.id} · ${manifest.version}\n\n'
      '${replace ? '相同 ID 不代表同一作者。替换会保留配置。\n' : ''}'
      '插件可以执行代码并访问网络，请只安装可信来源。Oho 不保证插件绝对安全。',
    )) {
      return;
    }
    await catalog.install(candidate, replace: replace);
  });

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(sourceCatalogProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('漫画源'),
        actions: [
          IconButton(
            tooltip: '导入 .js',
            onPressed: _busy || catalog == null ? null : () => _import(catalog),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: catalog == null
          ? const Center(child: Text('漫画源尚未初始化'))
          : ListenableBuilder(
              listenable: catalog.model,
              builder: (context, _) {
                final sources = catalog.installed;
                return Column(
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    Expanded(
                      child: sources.isEmpty
                          ? const Center(child: Text('暂无漫画源'))
                          : ReorderableListView(
                              buildDefaultDragHandles: false,
                              onReorderItem: (oldIndex, newIndex) {
                                if (_busy) return;
                                final ids = sources
                                    .map((s) => s.manifest.id)
                                    .toList();
                                ids.insert(newIndex, ids.removeAt(oldIndex));
                                _run(() => catalog.reorder(ids));
                              },
                              children: [
                                for (final (index, source) in sources.indexed)
                                  ListTile(
                                    key: ValueKey(source.manifest.id),
                                    title: Text(source.manifest.name),
                                    subtitle: Text(
                                      '${source.manifest.id} · ${source.manifest.version}'
                                      '${source.error == null ? '' : '\n${source.error}'}',
                                    ),
                                    isThreeLine: source.error != null,
                                    onTap: _busy || !source.enabled
                                        ? null
                                        : () => _run(() async {
                                            final plugin = await catalog.load(
                                              source.manifest.id,
                                            );
                                            if (!context.mounted) return;
                                            await Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    SourceSettingsPage(
                                                      catalog: catalog,
                                                      plugin: plugin,
                                                    ),
                                              ),
                                            );
                                          }),
                                    leading: Switch(
                                      value: source.enabled,
                                      onChanged: _busy
                                          ? null
                                          : (value) => _run(
                                              () => catalog.setEnabled(
                                                source.manifest.id,
                                                value,
                                              ),
                                            ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ReorderableDragStartListener(
                                          index: index,
                                          enabled: !_busy,
                                          child: const Padding(
                                            padding: EdgeInsets.all(12),
                                            child: Tooltip(
                                              message: '拖动排序',
                                              child: Icon(Icons.drag_handle),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: '移除',
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                          onPressed: _busy
                                              ? null
                                              : () => _run(() async {
                                                  if (await _confirm(
                                                    '移除漫画源？',
                                                    '删除插件、配置和凭据，保留收藏、历史与完整下载。未完成的下载任务将被取消并清理。',
                                                  )) {
                                                    await ref
                                                        .read(downloadsProvider)
                                                        ?.cancelSource(
                                                          source.manifest.id,
                                                        );
                                                    await catalog.remove(
                                                      source.manifest.id,
                                                    );
                                                  }
                                                }),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}
