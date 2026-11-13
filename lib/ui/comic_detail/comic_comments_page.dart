import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comments_view_model.dart';
import 'package:oho/ui/core/comics/comic_filters.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/source_avatar.dart';
import 'package:oho/ui/settings/comment_filter_settings_page.dart';

class ComicCommentsPage extends ConsumerStatefulWidget {
  const ComicCommentsPage({super.key, required this.comic, this.parent});
  final ComicIdentity comic;
  final ComicComment? parent;

  @override
  ConsumerState<ComicCommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends ConsumerState<ComicCommentsPage> {
  final _scroll = ScrollController();
  // Record keys use value equality, so navigating to a reply keeps its own page.
  Provider<CommentsViewModel> get _provider => widget.parent == null
      ? commentsViewModelProvider(widget.comic)
      : commentRepliesViewModelProvider((widget.comic, widget.parent!.id));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadNearEnd);
  }

  void _loadNearEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final controller = ref.read(_provider);
    if (_scroll.position.extentAfter < 400 &&
        controller.hasMore &&
        !controller.loading &&
        controller.error == null) {
      controller.loadNext();
    }
  }

  Future<void> _refresh() async {
    final pending = ref.read(_provider).refresh();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await pending;
  }

  Future<void> _openSettings() => showDialog<void>(
    context: context,
    builder: (context) {
      final controller = ref.read(_provider);
      final initialFilterEnabled = controller.filterEnabled;
      return AlertDialog(
        title: const Text('评论设置'),
        content: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('过滤规则'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CommentFilterSettingsPage(),
                  ),
                ),
              ),
              ComicFilterOptions(
                enabled: controller.filterEnabled,
                matchCount: controller.filterEnabled == initialFilterEnabled
                    ? controller.filteredCount
                    : null,
                onChanged: controller.setFilterEnabled,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(_provider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.items ?? const <ComicComment>[];
        final parent = widget.parent;
        final visibleParent = parent != null && !controller.hides(parent);
        final offset = visibleParent ? 1 : 0;
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadNearEnd());
        return Scaffold(
          appBar: AppBar(
            title: Text(parent == null ? '评论' : '回复'),
            actions: [
              IconButton(
                tooltip: '刷新',
                onPressed: controller.loading ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: '设置',
                onPressed: _openSettings,
                icon: const Icon(Icons.settings),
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
                itemCount: items.length + offset + 1,
                separatorBuilder: (_, index) =>
                    index < items.length + offset - 1
                    ? const Divider(indent: 16, endIndent: 16)
                    : const SizedBox.shrink(),
                itemBuilder: (context, index) {
                  if (visibleParent && index == 0) {
                    return _CommentTile(comic: widget.comic, comment: parent);
                  }
                  if (index == items.length + offset) {
                    if (items.isEmpty && !controller.loading) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: controller.loading
                            ? const CircularProgressIndicator()
                            : Text(parent == null ? '没有更多评论了' : '没有更多回复了'),
                      ),
                    );
                  }
                  final comment = items[index - offset];
                  return _CommentTile(
                    key: ValueKey(comment.id),
                    comic: widget.comic,
                    comment: comment,
                    onReplies:
                        controller.canReadReplies && comment.replyCount > 0
                        ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ComicCommentsPage(
                                comic: widget.comic,
                                parent: comment,
                              ),
                            ),
                          )
                        : null,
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

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    super.key,
    required this.comic,
    required this.comment,
    this.onReplies,
  });
  final ComicIdentity comic;
  final ComicComment comment;
  final VoidCallback? onReplies;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SourceAvatar(sourceId: comic.source, url: comment.avatarUrl),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                comment.author,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (comment.createdAt != null || comment.timeText != null)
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
              SelectableText(comment.content),
              if (onReplies != null)
                TextButton(
                  onPressed: onReplies,
                  child: Text('${comment.replyCount} 条回复'),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
