import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../services/downloads/downloads.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/library_metadata.dart';
import '../shared/page_error.dart';

class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key, this.comic});

  /// Null shows comics; a comic opens its second-level chapter list.
  final ComicSummary? comic;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    if (downloads == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('下载')),
        body: const Center(child: Text('下载尚未初始化')),
      );
    }
    return ListenableBuilder(
      listenable: downloads.model,
      builder: (context, _) {
        final tasks = downloads.tasks
            .where(
              (task) =>
                  comic == null ||
                  task.content.comic.identity.key == comic!.identity.key,
            )
            .toList();
        final contents = tasks.map((task) => task.content).toList()
          ..sort((a, b) => a.chapter.order.compareTo(b.chapter.order));
        final groups = <String, List<DownloadContent>>{};
        for (final content in contents) {
          groups.putIfAbsent(content.comic.identity.key, () => []).add(content);
        }
        final comicGroups = groups.values.toList();
        final chapterGroups = <String?, List<DownloadContent>>{};
        for (final content in contents) {
          (chapterGroups[content.chapter.groupId] ??= []).add(content);
        }
        final hasGroups = chapterGroups.keys.any((id) => id != null);
        final chapterRows = <Object>[
          for (final group in chapterGroups.values) ...[
            if (hasGroups) group.first.chapter.group ?? '默认',
            ...group,
          ],
        ];
        final pending = {for (final task in tasks) task.id: task};
        Future<void> control(bool pause) async {
          for (final task in tasks) {
            if (pause) {
              await downloads.pause(task.id);
            } else {
              await downloads.resume(task.id);
            }
          }
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(comic?.title ?? '下载'),
            actions: [
              IconButton(
                tooltip: '全部暂停',
                onPressed: tasks.isEmpty
                    ? null
                    : () => _run(context, () => control(true)),
                icon: const Icon(Icons.pause),
              ),
              IconButton(
                tooltip: '全部继续',
                onPressed: tasks.isEmpty
                    ? null
                    : () => _run(context, () => control(false)),
                icon: const Icon(Icons.play_arrow),
              ),
            ],
          ),
          body: downloads.error != null
              ? PageError(message: downloads.error!)
              : Column(
                  children: [
                    if (!downloads.networkAllowed && tasks.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          downloads.wifiOnly
                              ? '等待 Wi-Fi，手动暂停的任务需要继续'
                              : '等待网络连接',
                        ),
                      ),
                    Expanded(
                      child: contents.isEmpty
                          ? const Center(child: Text('暂无下载任务'))
                          : comic == null
                          ? LibraryView(
                              builder: (context, metadata) => ListView.builder(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                itemCount: comicGroups.length,
                                itemBuilder: (context, index) {
                                  final group = comicGroups[index];
                                  final summary = group.first.comic;
                                  final failed = group
                                      .where(
                                        (c) =>
                                            pending[c.id]?.state ==
                                            DownloadState.failed,
                                      )
                                      .length;
                                  // Prefer a downloaded first page, including partial checkpoints.
                                  final cover =
                                      group
                                          .where(
                                            (c) => pending[c.id]!.completed > 0,
                                          )
                                          .firstOrNull ??
                                      group.first;
                                  return ComicListItem(
                                    key: ValueKey(summary.identity.key),
                                    entry: metadata.decorate([
                                      ComicListEntry(
                                        id: summary.identity.key,
                                        identity: summary.identity,
                                        title: summary.title,
                                        summary: summary,
                                        cover: _DownloadThumbnail(
                                          key: ValueKey(
                                            '${cover.id}:${pending[cover.id]?.completed != 0}',
                                          ),
                                          downloads: downloads,
                                          content: cover,
                                        ),
                                        badge:
                                            metadata.sources?.installed
                                                .where(
                                                  (s) =>
                                                      s.manifest.id ==
                                                      summary.sourceId,
                                                )
                                                .firstOrNull
                                                ?.manifest
                                                .name ??
                                            summary.sourceId,
                                        footer: summary.readingMode == 'gallery'
                                            ? '整本画廊${failed == 0 ? '' : ' · 下载失败'}'
                                            : '${group.length} 章待完成${failed == 0 ? '' : ' · $failed 失败'}',
                                        onOpen: () => Navigator.of(context)
                                            .push<void>(
                                              MaterialPageRoute(
                                                builder: (_) => DownloadsPage(
                                                  comic: summary,
                                                ),
                                              ),
                                            ),
                                      ),
                                    ]).single,
                                    trailing: const SizedBox(
                                      height: 128,
                                      child: Icon(Icons.chevron_right),
                                    ),
                                  );
                                },
                              ),
                            )
                          : ListView.builder(
                              itemCount: chapterRows.length,
                              itemBuilder: (context, index) {
                                final row = chapterRows[index];
                                if (row is String) {
                                  return ListTile(
                                    title: Text(
                                      row,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                    dense: true,
                                  );
                                }
                                final content = row as DownloadContent;
                                final task = pending[content.id]!;
                                final resumable =
                                    task.state == DownloadState.paused ||
                                    task.state == DownloadState.failed;
                                return ListTile(
                                  title: Text(content.chapter.title),
                                  subtitle: Text(
                                    '${switch (task.state) {
                                      DownloadState.queued => downloads.networkAllowed ? '等待下载' : '等待网络',
                                      DownloadState.downloading => downloads.networkAllowed ? '下载中' : '等待网络',
                                      DownloadState.paused => '已暂停',
                                      DownloadState.failed => '失败',
                                    }} · ${task.completed} / ${content.pageCount == 0 ? '?' : content.pageCount}'
                                    '${task.error == null ? '' : '\n${task.error}'}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: resumable ? '继续或重试' : '暂停',
                                        onPressed: () => _run(
                                          context,
                                          () => resumable
                                              ? downloads.resume(task.id)
                                              : downloads.pause(task.id),
                                        ),
                                        icon: Icon(
                                          resumable
                                              ? Icons.play_arrow
                                              : Icons.pause,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '取消任务',
                                        onPressed: () => _run(
                                          context,
                                          () => downloads.cancel(task.id),
                                        ),
                                        icon: const Icon(Icons.close),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _DownloadThumbnail extends ConsumerStatefulWidget {
  const _DownloadThumbnail({
    super.key,
    required this.downloads,
    required this.content,
  });
  final DownloadService downloads;
  final DownloadContent content;

  @override
  ConsumerState<_DownloadThumbnail> createState() => _DownloadThumbnailState();
}

class _DownloadThumbnailState extends ConsumerState<_DownloadThumbnail> {
  late final Future<Uint8List?> _bytes = _load();

  Future<Uint8List?> _load() async {
    try {
      return await widget.downloads.cover(widget.content);
    } catch (_) {
      return ref.read(comicsProvider).thumbnail(widget.content.comic);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
