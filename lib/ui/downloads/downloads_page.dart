import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/downloads/download_progress.dart';
import 'package:oho/ui/downloads/downloads_view_model.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/reorderable_item.dart';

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

  Future<void> _cancelComic(
    BuildContext context,
    DownloadsViewModel downloads,
    ComicSummary summary,
  ) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: '取消漫画下载？',
      confirmLabel: '取消下载',
    );
    if (confirmed == true && context.mounted) {
      await _run(context, () => downloads.cancelComic(summary.identity));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsViewModelProvider(comic));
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
        final groups = downloads.comicGroups;
        final ids = comic == null
            ? groups.map((group) => group.first.comic.identity.key).toList()
            : tasks.map((task) => task.id).toList();
        // A stopped queue must offer recovery even with committed runnable states.
        final pauseAll =
            downloads.error == null &&
            tasks.any(
              (task) =>
                  task.state == DownloadState.queued ||
                  task.state == DownloadState.downloading,
            );
        return Scaffold(
          appBar: AppBar(
            title: Text(comic?.title ?? '下载'),
            actions: [
              IconButton(
                tooltip: pauseAll ? '全部暂停' : '全部继续',
                onPressed: tasks.isEmpty
                    ? null
                    : () => _run(context, () => downloads.controlAll(pauseAll)),
                icon: Icon(pauseAll ? Icons.pause : Icons.play_arrow),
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
                      child: tasks.isEmpty
                          ? const Center(child: Text('暂无下载任务'))
                          : ReorderableListView.builder(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              buildDefaultDragHandles: false,
                              proxyDecorator: buildReorderProxy,
                              onReorderStart: reorderStarted,
                              onReorderItem: (from, to) {
                                final order = List.of(ids);
                                order.insert(to, order.removeAt(from));
                                _run(context, () => downloads.reorder(order));
                              },
                              itemCount: ids.length,
                              itemBuilder: (context, index) {
                                if (comic != null) {
                                  final task = tasks[index];
                                  final resumable =
                                      task.state == DownloadState.paused ||
                                      task.state == DownloadState.failed;
                                  return _DownloadItem(
                                    key: ValueKey(task.id),
                                    index: index,
                                    reorderEnabled: !downloads.reordering,
                                    title: task.content.chapter.title,
                                    progress: DownloadProgress([task]),
                                    status: switch (task.state) {
                                      DownloadState.queued =>
                                        downloads.networkAllowed
                                            ? '等待下载'
                                            : '等待网络',
                                      DownloadState.downloading =>
                                        downloads.networkAllowed
                                            ? '下载中'
                                            : '等待网络',
                                      DownloadState.paused => '已暂停',
                                      DownloadState.failed => '下载失败',
                                      DownloadState.completed => '已完成',
                                    },
                                    error: task.error,
                                    controls:
                                        task.state == DownloadState.completed
                                        ? null
                                        : _DownloadControls(
                                            pause: !resumable,
                                            controlTooltip: resumable
                                                ? '继续或重试'
                                                : '暂停',
                                            cancelTooltip: '取消任务',
                                            onControl: () => _run(
                                              context,
                                              () => resumable
                                                  ? downloads.resume(task.id)
                                                  : downloads.pause(task.id),
                                            ),
                                            onCancel: () => _run(
                                              context,
                                              () => downloads.cancel(task.id),
                                            ),
                                          ),
                                  );
                                }
                                final group = groups[index];
                                final summary = group.first.comic;
                                final progress = downloads.progress(group);
                                final cover = group.first;
                                return _DownloadItem(
                                  key: ValueKey(summary.identity.key),
                                  index: index,
                                  reorderEnabled: !downloads.reordering,
                                  title: summary.title,
                                  progress: progress,
                                  // Chapter preparation briefly returns each task to queued.
                                  // Keep the comic's active state stable across those handoffs.
                                  status: progress.runnable
                                      ? downloads.networkAllowed
                                            ? '下载中'
                                            : '等待网络'
                                      : null,
                                  cover: _DownloadThumbnail(
                                    key: ValueKey(summary.identity.key),
                                    downloads: downloads.repository,
                                    content: cover,
                                  ),
                                  onOpen: () => Navigator.of(context)
                                      .push<void>(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              DownloadsPage(comic: summary),
                                        ),
                                      ),
                                  controls: _DownloadControls(
                                    pause: progress.runnable,
                                    controlTooltip: progress.runnable
                                        ? '暂停漫画'
                                        : '继续漫画',
                                    cancelTooltip: '取消漫画下载',
                                    onControl: () => _run(
                                      context,
                                      () => downloads.controlComic(
                                        summary.identity,
                                        progress.runnable,
                                      ),
                                    ),
                                    onCancel: () => _cancelComic(
                                      context,
                                      downloads,
                                      summary,
                                    ),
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

/// Controls share only the title row. Progress always gets the full content width.
class _DownloadItem extends StatelessWidget {
  const _DownloadItem({
    super.key,
    required this.title,
    required this.progress,
    required this.controls,
    required this.index,
    required this.reorderEnabled,
    this.cover,
    this.status,
    this.error,
    this.onOpen,
  });

  final String title;
  final DownloadProgress progress;
  final Widget? controls;
  final int index;
  final bool reorderEnabled;
  final Widget? cover;
  final String? status;
  final String? error;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            if (controls != null) const SizedBox(width: 72, height: 36),
          ],
        ),
        const SizedBox(height: 16),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        DownloadProgressBar(progress: progress, status: status),
      ],
    );
    return ReorderablePressFeedback(
      child: InkWell(
        onTap: onOpen,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        // Overlay controls so their hit targets never reach the drag listener.
        child: Stack(
          children: [
            ReorderablePressRegion(
              index: index,
              enabled: reorderEnabled,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: cover == null
                    ? content
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: cover,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 128),
                              child: content,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            if (controls != null)
              PositionedDirectional(top: 8, end: 12, child: controls!),
          ],
        ),
      ),
    );
  }
}

class _DownloadControls extends StatelessWidget {
  const _DownloadControls({
    required this.pause,
    required this.controlTooltip,
    required this.cancelTooltip,
    required this.onControl,
    required this.onCancel,
  });

  final bool pause;
  final String controlTooltip;
  final String cancelTooltip;
  final VoidCallback onControl;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: controlTooltip,
        style: compactIconButtonStyle(),
        onPressed: onControl,
        icon: Icon(pause ? Icons.pause : Icons.play_arrow),
      ),
      IconButton(
        tooltip: cancelTooltip,
        style: compactIconButtonStyle(),
        onPressed: onCancel,
        icon: const Icon(Icons.close),
      ),
    ],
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
      return ref.read(comicRepositoryProvider).thumbnail(widget.content.comic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cached = widget.downloads.cachedCover(widget.content.comic.identity);
    // A cover saved by the worker can replace an initially missing cover without
    // restarting the read or dropping the existing image on chapter transitions.
    if (cached != null) {
      return ComicCover.snapshot(
        AsyncSnapshot.withData(ConnectionState.done, cached),
      );
    }
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (_, snapshot) => ComicCover.snapshot(snapshot),
    );
  }
}
