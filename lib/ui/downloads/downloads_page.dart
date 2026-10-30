import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/downloads/downloads.dart';

class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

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
        final groups = <String, List<DownloadTask>>{};
        for (final task in downloads.tasks) {
          groups
              .putIfAbsent(task.content.comic.identity.key, () => [])
              .add(task);
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('下载'),
            actions: [
              IconButton(
                tooltip: '全部暂停',
                onPressed: downloads.tasks.isEmpty
                    ? null
                    : () => _run(context, downloads.pause),
                icon: const Icon(Icons.pause),
              ),
              IconButton(
                tooltip: '全部继续',
                onPressed: downloads.tasks.isEmpty
                    ? null
                    : () => _run(context, downloads.resume),
                icon: const Icon(Icons.play_arrow),
              ),
            ],
          ),
          body: Column(
            children: [
              if (downloads.error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(downloads.error!),
                ),
              if (!downloads.networkAllowed && downloads.tasks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    downloads.wifiOnly ? '等待 Wi-Fi，手动暂停的任务需要继续' : '等待网络连接',
                  ),
                ),
              Expanded(
                child: groups.isEmpty
                    ? const Center(child: Text('暂无下载任务'))
                    : ListView(
                        children: [
                          for (final tasks in groups.values) ...[
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                tasks.first.content.comic.title,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            for (final task in tasks)
                              ListTile(
                                title: Text(task.content.chapter.title),
                                subtitle: Text(
                                  '${switch (task.state) {
                                    DownloadState.queued => downloads.networkAllowed ? '等待下载' : '等待网络',
                                    DownloadState.downloading => downloads.networkAllowed ? '下载中' : '等待网络',
                                    DownloadState.paused => '已暂停',
                                    DownloadState.failed => '失败',
                                  }} · ${task.completed} / ${task.content.pageCount == 0 ? '?' : task.content.pageCount}'
                                  '${task.error == null ? '' : '\n${task.error}'}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip:
                                          task.state == DownloadState.paused ||
                                              task.state == DownloadState.failed
                                          ? '继续或重试'
                                          : '暂停',
                                      onPressed: () => _run(
                                        context,
                                        () =>
                                            task.state ==
                                                    DownloadState.paused ||
                                                task.state ==
                                                    DownloadState.failed
                                            ? downloads.resume(task.id)
                                            : downloads.pause(task.id),
                                      ),
                                      icon: Icon(
                                        task.state == DownloadState.paused ||
                                                task.state ==
                                                    DownloadState.failed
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
                              ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
