import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';
import 'package:oho/ui/core/comics/chapter_group_selector.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/actions.dart';
import 'package:oho/ui/core/comics/comic_rating_stars.dart';
import 'package:oho/ui/core/comics/comic_tags.dart';

class ComicDetailHeader extends ConsumerStatefulWidget {
  const ComicDetailHeader({
    super.key,
    required this.controller,
    required this.previous,
    required this.isFavorite,
    required this.queued,
    required this.queueReady,
    required this.favoritesReady,
    required this.canDownload,
    required this.historyLoading,
    required this.editingReadLater,
    required this.editingFavorite,
    required this.coverKey,
    required this.informationKey,
    required this.loadCover,
    required this.onCover,
    required this.onReadLater,
    required this.onFavorite,
    required this.onComments,
    this.onLike,
    this.onFollowing,
    this.following = false,
    required this.onDownload,
    required this.onRead,
    required this.onReadFromBeginning,
  });
  final ComicDetailViewModel controller;
  final HistoryEntry? previous;
  final bool isFavorite;
  final bool queued;
  final bool queueReady;
  final bool favoritesReady;
  final bool canDownload;
  final bool historyLoading;
  final bool editingReadLater;
  final bool editingFavorite;
  final Object coverKey;
  final Object informationKey;
  final Future<Uint8List?> Function() loadCover;
  final VoidCallback onCover;
  final VoidCallback onReadLater;
  final VoidCallback onFavorite;
  final VoidCallback onComments;
  final VoidCallback? onLike;
  final VoidCallback? onFollowing;
  final bool following;
  final VoidCallback onDownload;
  final VoidCallback onRead;
  final VoidCallback onReadFromBeginning;
  @override
  ConsumerState<ComicDetailHeader> createState() => _ComicDetailHeaderState();
}

class _ComicDetailHeaderState extends ConsumerState<ComicDetailHeader>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _descriptionExpanded = false;
  @override
  void didUpdateWidget(ComicDetailHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.informationKey != widget.informationKey) {
      _descriptionExpanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final display = ref.watch(comicDisplayProvider);
    return _build(context, display);
  }

  Widget _build(BuildContext context, ComicDisplay display) {
    final details = widget.controller.details;
    final summary = details.summary;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final projection = display.project(summary);
    final groups = projection.detail;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 104,
                height: 148,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: widget.onCover,
                    child: _DetailCover(
                      key: ValueKey(widget.coverKey),
                      load: widget.loadCover,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      summary.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (details.detailSubtitle?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        details.detailSubtitle!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      summary.sourceId,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (widget.previous != null)
                OutlinedButton.icon(
                  style: _secondaryActionStyle,
                  onPressed:
                      widget.historyLoading ||
                          widget.controller.loadingDetails ||
                          widget.controller.detailError != null
                      ? null
                      : widget.onReadFromBeginning,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('从头开始'),
                ),
              OutlinedButton.icon(
                style: _secondaryActionStyle,
                onPressed: !widget.queueReady || widget.editingReadLater
                    ? null
                    : widget.onReadLater,
                icon: Icon(
                  widget.queued
                      ? Icons.watch_later
                      : Icons.watch_later_outlined,
                ),
                label: const Text('稍后再看'),
              ),
              OutlinedButton.icon(
                style: _secondaryActionStyle,
                onPressed: !widget.favoritesReady || widget.editingFavorite
                    ? null
                    : widget.onFavorite,
                icon: Icon(
                  widget.isFavorite ? Icons.bookmark : Icons.bookmark_border,
                  color: widget.favoritesReady ? colors.primary : null,
                ),
                label: Text(widget.isFavorite ? '已收藏' : '收藏'),
              ),
              if (summary.sourceId != 'local')
                OutlinedButton.icon(
                  style: _secondaryActionStyle,
                  onPressed: widget.onFollowing,
                  icon: Icon(
                    widget.following
                        ? Icons.notifications_active
                        : Icons.notifications_none,
                  ),
                  label: Text(widget.following ? '已追更' : '追更'),
                ),
              if (widget.controller.canLike)
                OutlinedButton.icon(
                  style: _secondaryActionStyle,
                  onPressed:
                      widget.controller.busy ||
                          (details.isLiked && !details.canUnlike)
                      ? null
                      : widget.onLike,
                  icon: Icon(
                    details.isLiked ? Icons.favorite : Icons.favorite_border,
                  ),
                  label: Text(details.likesCount?.toString() ?? '点赞'),
                ),
              if (widget.controller.canComment)
                OutlinedButton.icon(
                  style: _secondaryActionStyle,
                  onPressed: widget.onComments,
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text(summary.commentCount?.toString() ?? '评论'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (widget.canDownload) ...[
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        widget.controller.loadingDetails ||
                            widget.controller.detailError != null
                        ? null
                        : widget.onDownload,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('下载'),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      widget.historyLoading ||
                          widget.controller.loadingDetails ||
                          widget.controller.detailError != null
                      ? null
                      : widget.onRead,
                  icon: const Icon(Icons.play_circle_outline),
                  label: Text(widget.previous == null ? '开始阅读' : '继续阅读'),
                ),
              ),
            ],
          ),
          if (widget.previous != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history, color: colors.primary, size: 20),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.controller.isGallery
                          ? '上次阅读：第 ${widget.previous!.pageIndex + 1} 页'
                          : '上次阅读：${widget.previous!.title} · 第 ${widget.previous!.pageIndex + 1} 页',
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (details.description?.trim().isNotEmpty == true) ...[
            _sectionHeading('简介'),
            _description(details.description!),
          ],
          if (groups.isNotEmpty || details.status?.isNotEmpty == true) ...[
            _sectionHeading('信息'),
            for (final (index, group) in groups.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: group.type == 'rating'
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(group.label),
                          for (final item in group.items)
                            ComicRatingStars(rating: item.rating!),
                        ],
                      )
                    : ComicTags(
                        items: group.items,
                        labels: [
                          for (final item in group.items)
                            display.label(summary, item),
                        ],
                        onOpen: (item) => ref.read(openComicItemProvider)(
                          context,
                          ref,
                          summary,
                          item,
                        ),
                        canOpen: (item) => display.canOpen(summary, item),
                        compact: false,
                        colorIndex: index,
                        groupLabel: display.groupLabel(
                          summary,
                          group.label,
                          group.items,
                        ),
                        originalGroupLabel: group.label,
                      ),
              ),
            if (details.status?.isNotEmpty == true)
              TagPill(text: details.status!, index: groups.length),
          ],
          if (!widget.controller.isGallery) ...[
            const Padding(
              padding: EdgeInsets.only(top: 12, bottom: 4),
              child: Divider(),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '章节',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: widget.controller.descending ? '倒序' : '正序',
                  onPressed: widget.controller.toggleOrder,
                  icon: Icon(
                    widget.controller.descending
                        ? Icons.arrow_upward
                        : Icons.arrow_downward,
                  ),
                ),
              ],
            ),
            if (widget.controller.hasChapterGroups)
              ChapterGroupSelector(
                groups: widget.controller.chapterGroups,
                selected: widget.controller.selectedGroup,
                onSelected: widget.controller.selectGroup,
              ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _expansionButton({
    required bool expanded,
    required String label,
    required VoidCallback onPressed,
  }) => TextButton(
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(expanded ? Icons.expand_less : Icons.expand_more),
        const SizedBox(width: 8),
        Text(label),
      ],
    ),
  );

  Widget _description(String description) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style
          .merge(Theme.of(context).textTheme.bodyMedium);
      final painter = TextPainter(
        text: TextSpan(text: description, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 4,
        ellipsis: '…',
      )..layout(maxWidth: constraints.maxWidth);
      final canExpand = painter.didExceedMaxLines;
      painter.dispose();
      final collapsed = canExpand && !_descriptionExpanded;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionArea(
            child: Text(
              description,
              style: style,
              maxLines: collapsed ? 4 : null,
              overflow: collapsed
                  ? TextOverflow.ellipsis
                  : TextOverflow.visible,
            ),
          ),
          if (canExpand)
            Center(
              child: _expansionButton(
                expanded: _descriptionExpanded,
                label: _descriptionExpanded ? '收起简介' : '展开简介',
                onPressed: () => setState(
                  () => _descriptionExpanded = !_descriptionExpanded,
                ),
              ),
            ),
        ],
      );
    },
  );

  ButtonStyle get _secondaryActionStyle => OutlinedButton.styleFrom(
    foregroundColor: Theme.of(context).colorScheme.onSurface,
  );

  Widget _sectionHeading(String title) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
      ],
    ),
  );
}

class _DetailCover extends StatefulWidget {
  const _DetailCover({super.key, this.load});
  final Future<Uint8List?> Function()? load;
  @override
  State<_DetailCover> createState() => _DetailCoverState();
}

class _DetailCoverState extends State<_DetailCover> {
  late final _bytes = widget.load?.call();
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
