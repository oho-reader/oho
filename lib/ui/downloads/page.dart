import 'package:oho/ui/downloads/view_model.dart';
import 'package:oho/ui/downloads/progress.dart';

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/theme.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/annotations.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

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
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('操作失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsViewModelProvider(comic));
    final sourceNames = ref.watch(sourceNamesProvider);
    if (downloads == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('下载')),
        body: const Center(child: Text('下载尚未初始化')),
      );
    }
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final tasks = downloads.tasks;
        final contents = downloads.contents;
        final comicGroups = downloads.comicGroups;
        final pending = downloads.pending;
        return Scaffold(
          appBar: AppBar(
            title: Text(comic?.title ?? '下载'),
            actions: [
              IconButton(
                tooltip: '全部暂停',
                onPressed:
                    tasks.any(
                      (task) =>
                          task.state == DownloadState.queued ||
                          task.state == DownloadState.downloading,
                    )
                    ? () => _run(context, () => downloads.controlAll(true))
                    : null,
                icon: const Icon(Icons.pause),
              ),
              IconButton(
                tooltip: '全部继续',
                onPressed:
                    (downloads.error != null && tasks.isNotEmpty) ||
                        tasks.any(
                          (task) =>
                              task.state == DownloadState.paused ||
                              task.state == DownloadState.failed,
                        )
                    ? () => _run(context, () => downloads.controlAll(false))
                    : null,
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
                          ? const SizedBox.expand()
                          : comic == null
                          ? Consumer(
                              builder: (context, ref, _) =>
                                  ReorderableListView.builder(
                                    buildDefaultDragHandles: false,
                                    onReorderItem: (oldIndex, newIndex) => _run(
                                      context,
                                      () => downloads.reorderComics(
                                        oldIndex,
                                        newIndex,
                                      ),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    itemCount: comicGroups.length,
                                    itemBuilder: (context, index) {
                                      final group = comicGroups[index];
                                      final summary = group.first.comic;
                                      final progress = downloads.progress(
                                        group,
                                      );
                                      // Prefer a downloaded first page, including partial checkpoints.
                                      final cover =
                                          group
                                              .where(
                                                (c) =>
                                                    pending[c.id]!.completed >
                                                    0,
                                              )
                                              .firstOrNull ??
                                          group.first;
                                      return Column(
                                        key: ValueKey(summary.identity.key),
                                        children: [
                                          ComicListItem(
                                            entry: ref
                                                .watch(comicAnnotationsProvider)
                                                .decorate([
                                                  ComicListEntry(
                                                    id: summary.identity.key,
                                                    identity: summary.identity,
                                                    title: summary.title,
                                                    summary: summary,
                                                    cover: _DownloadThumbnail(
                                                      key: ValueKey(
                                                        '${cover.id}:${pending[cover.id]?.completed != 0}',
                                                      ),
                                                      downloads:
                                                          downloads.repository,
                                                      content: cover,
                                                    ),
                                                    badge:
                                                        sourceNames[summary
                                                            .sourceId] ??
                                                        summary.sourceId,
                                                    onOpen: () =>
                                                        Navigator.of(
                                                          context,
                                                        ).push<void>(
                                                          MaterialPageRoute(
                                                            builder: (_) =>
                                                                DownloadsPage(
                                                                  comic:
                                                                      summary,
                                                                ),
                                                          ),
                                                        ),
                                                  ),
                                                ])
                                                .single,
                                            trailing: SizedBox(
                                              height: 128,
                                              child: Column(
                                                children: [
                                                  IconButton(
                                                    tooltip: progress.runnable
                                                        ? '暂停漫画'
                                                        : '开始漫画',
                                                    onPressed: () => _run(
                                                      context,
                                                      () => downloads
                                                          .controlComic(
                                                            summary.identity,
                                                            progress.runnable,
                                                          ),
                                                    ),
                                                    icon: Icon(
                                                      progress.runnable
                                                          ? Icons.pause
                                                          : Icons.play_arrow,
                                                    ),
                                                  ),
                                                  _DownloadDragHandle(
                                                    index: index,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              124,
                                              0,
                                              16,
                                              12,
                                            ),
                                            child: DownloadProgressBar(
                                              progress: progress,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                            )
                          : ReorderableListView.builder(
                              buildDefaultDragHandles: false,
                              onReorderItem: (oldIndex, newIndex) => _run(
                                context,
                                () => downloads.reorderChapters(
                                  oldIndex,
                                  newIndex,
                                ),
                              ),
                              itemCount: contents.length,
                              itemBuilder: (context, index) {
                                final content = contents[index];
                                final task = pending[content.id]!;
                                final resumable =
                                    task.state == DownloadState.paused ||
                                    task.state == DownloadState.failed;
                                return ListTile(
                                  key: ValueKey(task.id),
                                  leading: _DownloadDragHandle(index: index),
                                  title: Text(content.chapter.title),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${content.chapter.group == null ? '' : '${content.chapter.group} · '}'
                                        '${switch (task.state) {
                                          DownloadState.queued => downloads.networkAllowed ? '等待下载' : '等待网络',
                                          DownloadState.downloading => downloads.networkAllowed ? '下载中' : '等待网络',
                                          DownloadState.paused => '已暂停',
                                          DownloadState.failed => '失败',
                                        }}',
                                      ),
                                      DownloadProgressBar(
                                        progress: DownloadProgress([task]),
                                      ),
                                      if (task.error != null) Text(task.error!),
                                    ],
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
                                        style: destructiveButtonStyle(context),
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

class _DownloadDragHandle extends StatelessWidget {
  const _DownloadDragHandle({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    child: const Padding(
      padding: EdgeInsets.all(12),
      child: Tooltip(
        message: '拖动排序',
        triggerMode: TooltipTriggerMode.manual,
        child: Icon(Icons.drag_handle),
      ),
    ),
  );
}

class _DownloadThumbnail extends ConsumerStatefulWidget {
  const _DownloadThumbnail({
    super.key,
    required this.downloads,
    required this.content,
  });
  final DownloadRepository downloads;
  final ChapterDownloadInfo content;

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
