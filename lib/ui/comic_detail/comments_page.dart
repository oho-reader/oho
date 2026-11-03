import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';
import '../shared/loading_overlay.dart';
import '../shared/source_cover.dart';
import 'comments_controller.dart';

class CommentsPage extends ConsumerStatefulWidget {
  const CommentsPage({super.key, required this.comic});
  final ComicIdentity comic;

  @override
  ConsumerState<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends ConsumerState<CommentsPage> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadNearEnd);
  }

  void _loadNearEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final controller = ref.read(commentsControllerProvider(widget.comic));
    if (_scroll.position.extentAfter < 400 &&
        controller.hasMore &&
        !controller.loading &&
        controller.error == null) {
      controller.loadNext();
    }
  }

  Future<void> _refresh() async {
    final pending = ref
        .read(commentsControllerProvider(widget.comic))
        .refresh();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await pending;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(commentsControllerProvider(widget.comic));
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.items ?? const <ComicComment>[];
        // Also fill a viewport that is taller than a single comment page.
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadNearEnd());
        return Scaffold(
          appBar: AppBar(
            title: const Text('评论'),
            actions: [
              IconButton(
                tooltip: '刷新',
                onPressed: controller.loading ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: LoadingOverlay(
            loading: controller.loading && items.isEmpty,
            error: controller.error == null
                ? null
                : '评论加载失败：${controller.error}',
            onRetry: controller.loadNext,
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView.separated(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: items.length + 1,
                separatorBuilder: (_, index) => index < items.length - 1
                    ? const Divider(indent: 16, endIndent: 16)
                    : const SizedBox.shrink(),
                itemBuilder: (context, index) {
                  if (index == items.length) {
                    if (items.isEmpty && !controller.loading) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: controller.loading
                            ? const CircularProgressIndicator()
                            : const Text('没有更多评论了'),
                      ),
                    );
                  }
                  final comment = items[index];
                  return Padding(
                    key: ValueKey(comment.id),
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
                                sourceId: widget.comic.source,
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
                                  style: Theme.of(context).textTheme.bodySmall,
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
        );
      },
    );
  }
}
