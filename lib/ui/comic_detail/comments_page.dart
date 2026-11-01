import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/retry_message.dart';
import '../shared/source_cover.dart';
import 'comments_controller.dart';

class CommentsPage extends ConsumerWidget {
  const CommentsPage({super.key, required this.comic});
  final ComicIdentity comic;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(commentsControllerProvider(comic));
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('评论'),
          actions: [
            IconButton(
              tooltip: '刷新',
              onPressed: controller.loading ? null : controller.refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: [
            if (controller.loading) const LinearProgressIndicator(),
            if (controller.error != null)
              RetryMessage(
                message: '评论加载失败：${controller.error}',
                onRetry: () => controller.load(controller.page),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: controller.refresh,
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: controller.items?.isNotEmpty == true
                      ? controller.items!.length
                      : 1,
                  separatorBuilder: (_, _) =>
                      const Divider(indent: 16, endIndent: 16),
                  itemBuilder: (context, index) {
                    if (controller.items?.isNotEmpty != true) {
                      return Padding(
                        padding: const EdgeInsets.all(48),
                        child: Center(
                          child: Text(
                            controller.loading
                                ? '正在加载评论…'
                                : controller.error != null
                                ? '无法读取评论'
                                : '暂无评论',
                          ),
                        ),
                      );
                    }
                    final comment = controller.items![index];
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (comment.avatarUrl != null) ...[
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: ClipOval(
                                child: SourceCover(
                                  sourceId: comic.source,
                                  url: comment.avatarUrl,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  comment.author,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                if (comment.createdAt != null ||
                                    comment.timeText != null)
                                  Text(
                                    comment.createdAt == null
                                        ? comment.timeText!
                                        : comment.createdAt!
                                              .toLocal()
                                              .toIso8601String()
                                              .substring(0, 16)
                                              .replaceAll('T', ' '),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                const SizedBox(height: 8),
                                Text(comment.content),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: ComicPaginationBar(
          state: controller.pagination,
          onPrevious: () => controller.load(controller.page - 1),
          onNext: () => controller.load(controller.page + 1),
          onJump: controller.load,
        ),
      ),
    );
  }
}
