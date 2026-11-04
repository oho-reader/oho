import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/ui/comic_detail/view_model.dart';
import 'package:oho/ui/core/comics/chapter_groups.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/caption.dart';
import 'package:oho/ui/core/comics/rating.dart';
import 'package:oho/ui/core/comics/tags.dart';

class ComicDetailHeader extends StatefulWidget {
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
    required this.opening,
    required this.coverKey,
    required this.informationKey,
    required this.loadCover,
    required this.onCover,
    required this.onReadLater,
    required this.onFavorite,
    required this.onComments,
    required this.onDownload,
    required this.onRead,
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
  final bool opening;
  final Object coverKey;
  final Object informationKey;
  final Future<Uint8List?> Function() loadCover;
  final VoidCallback onCover;
  final VoidCallback onReadLater;
  final VoidCallback onFavorite;
  final VoidCallback onComments;
  final VoidCallback onDownload;
  final VoidCallback onRead;
  @override
  State<ComicDetailHeader> createState() => _ComicDetailHeaderState();
}

class _ComicDetailHeaderState extends State<ComicDetailHeader>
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
    final details = widget.controller.details;
    final summary = details.summary;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final groups = summary.tagGroups;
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
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ComicCaption(comic: summary, showRating: false),
                    const SizedBox(height: 8),
                    Text(
                      summary.sourceId,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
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
                label: Text(widget.queued ? '取消稍后再看' : '稍后再看'),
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
              if (widget.controller.canComment)
                OutlinedButton.icon(
                  style: _secondaryActionStyle,
                  onPressed: widget.onComments,
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('评论'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (widget.canDownload) ...[
                Expanded(
                  child: FilledButton.icon(
                    style: _primaryActionStyle,
                    onPressed:
                        widget.controller.loadingDetails ||
                            widget.controller.detailError != null ||
                            widget.controller.details.offline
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
                  style: _primaryActionStyle,
                  onPressed:
                      widget.opening ||
                          widget.historyLoading ||
                          widget.controller.loadingDetails ||
                          widget.controller.detailError != null
                      ? null
                      : widget.onRead,
                  icon: const Icon(Icons.play_circle_outline),
                  label: Text(
                    widget.opening
                        ? '打开中…'
                        : widget.previous == null
                        ? '开始阅读'
                        : '继续阅读',
                  ),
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
          if (details.offline)
            ListTile(
              leading: const Icon(Icons.offline_pin_outlined),
              title: Text('正在读取离线快照，仅显示已下载内容。源信息更新失败：${details.sourceError}'),
              trailing: IconButton(
                tooltip: '重试在线加载',
                onPressed: widget.controller.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ),

          if (details.description?.trim().isNotEmpty == true) ...[
            _sectionHeading('简介'),
            _description(details.description!),
          ],
          if (summary.rating != null ||
              groups.isNotEmpty ||
              details.status?.isNotEmpty == true) ...[
            _sectionHeading('信息'),
            if (summary.rating case final rating?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ComicRatingStars(rating: rating),
              ),
            for (final (index, entry) in groups.entries.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ComicTags(
                  comic: ComicSummary(
                    sourceId: summary.sourceId,
                    id: summary.id,
                    title: summary.title,
                    tags: entry.value,
                  ),
                  compact: false,
                  includeMetadata: true,
                  colorIndex: index,
                  groupLabel: entry.key,
                ),
              ),
            if (details.status?.isNotEmpty == true)
              TagPill(text: details.status!, index: groups.length),
          ],
          if (!widget.controller.isGallery) ...[
            const Padding(
              padding: EdgeInsets.only(top: 20, bottom: 12),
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
                  onPressed: widget.controller.loadingChapters
                      ? null
                      : widget.controller.toggleOrder,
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
          .merge(Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6));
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
    minimumSize: const Size(0, 42),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    shape: const StadiumBorder(),
    foregroundColor: Theme.of(context).colorScheme.onSurface,
  );

  ButtonStyle get _primaryActionStyle => FilledButton.styleFrom(
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    shape: const StadiumBorder(),
  );

  Widget _sectionHeading(String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 16),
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
