import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';
import '../shared/comic_strip.dart';
import 'comments_page.dart';

class ComicDetailExtras extends StatelessWidget {
  const ComicDetailExtras({
    super.key,
    required this.details,
    required this.canComment,
  });
  final ComicDetails details;
  final bool canComment;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (details.updatedAt != null ||
          details.viewCount != null ||
          details.likeCount != null) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            if (details.updatedAt != null)
              Text(
                '更新：${details.updatedAt!.toLocal().toIso8601String().substring(0, 16).replaceAll('T', ' ')}',
              ),
            if (details.viewCount != null) Text('浏览：${details.viewCount}'),
            if (details.likeCount != null) Text('点赞：${details.likeCount}'),
          ],
        ),
      ],
      if (canComment)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CommentsPage(comic: details.summary.identity),
              ),
            ),
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('查看评论'),
          ),
        ),
      if (details.related.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 12),
          child: Text('相关推荐', style: Theme.of(context).textTheme.titleLarge),
        ),
        ComicStrip(comics: details.related),
      ],
    ],
  );
}
