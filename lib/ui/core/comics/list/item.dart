import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/rating.dart';
import 'package:oho/ui/core/comics/source_badge.dart';
import 'package:oho/ui/core/comics/tags.dart';

/// Page-supplied content and actions. Library state is resolved by callers.
class ComicListEntry {
  const ComicListEntry({
    required this.id,
    required this.title,
    required this.cover,
    required this.onOpen,
    this.coverLabel,
    this.summary,
    this.footer,
    this.badge,
    this.useSourceMetadata = false,
    this.identity,
    this.isFavorite = false,
    this.showSubtitle = true,
    this.showTags = true,
    this.chapters = const [],
  });

  final ComicSummary? summary;
  final String id;
  final String title;
  final Widget cover;
  final VoidCallback? onOpen;
  final String? coverLabel;
  final String? footer;
  final String? badge;

  /// Source browsing uses the source's rating, footer and optional corner label.
  /// Library pages instead provide contextual footer/badge text.
  final bool useSourceMetadata;
  final ComicIdentity? identity;
  final bool isFavorite;
  final bool showSubtitle;
  final bool showTags;
  final List<ComicChapterSelection> chapters;
  Iterable<String> get selectionIds =>
      chapters.isEmpty ? [id] : chapters.map((c) => c.id);
}

class ComicChapterSelection {
  const ComicChapterSelection(this.id, this.title, {this.group});
  final String id;
  final String title;
  final String? group;
}

/// The single horizontal comic-row layout; selection state belongs to callers.
class ComicListItem extends StatelessWidget {
  const ComicListItem({
    super.key,
    required this.entry,
    this.selecting = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
  });

  final ComicListEntry entry;
  final bool selecting;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Ink(
    color: selected ? Theme.of(context).colorScheme.secondaryContainer : null,
    child: InkWell(
      onTap: onTap ?? entry.onOpen,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 96,
                height: 128,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    entry.cover,
                    if (entry.isFavorite || entry.coverLabel != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        child: ComicCoverBadge(
                          isFavorite: entry.isFavorite,
                          label: entry.coverLabel,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: IgnorePointer(
                ignoring: selecting,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 128),
                  child: ComicListItemContent(entry: entry),
                ),
              ),
            ),
            ?trailing,
            if (selecting) ...[
              const SizedBox(width: 16),
              Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Title, subtitle, adaptive tags, stars and a fixed optional corner-label slot.
class ComicListItemContent extends ConsumerWidget {
  const ComicListItemContent({super.key, required this.entry});

  final ComicListEntry entry;

  Size _measure(
    BuildContext context,
    String text,
    TextStyle style,
    double width,
    int maxLines,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(0, width));
    final size = painter.size;
    painter.dispose();
    return size;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourceCatalogProvider)?.registry;
    final translation = ref.watch(tagTranslationProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([sources, translation]),
      builder: (context, _) => _build(context, ref),
    );
  }

  Widget _build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, constraints) {
      final summary = entry.summary;
      final sources = ref.watch(sourceCatalogProvider)?.registry;
      final translation = ref.watch(tagTranslationProvider);
      final subtitle = entry.showSubtitle
          ? _nonempty(
              summary?.listSubtitle(
                label: (tag) =>
                    translation?.label(
                      tag,
                      tagSystem: sources?.tagSystem(summary.sourceId),
                    ) ??
                    tag.name,
              ),
            )
          : null;
      final footer = _nonempty(
        entry.useSourceMetadata ? summary?.footer : entry.footer,
      );
      final badge = _nonempty(
        entry.useSourceMetadata ? summary?.badge?.text : entry.badge,
      );
      final rating = entry.useSourceMetadata ? summary?.rating : null;
      final excludedGroup = entry.useSourceMetadata
          ? summary?.badge?.tagGroup
          : null;
      final excludedGroups = {
        ?excludedGroup,
        ...?summary?.listSubtitleTagGroups,
      };
      final hasTags =
          entry.showTags &&
          summary != null &&
          summary.tags.any(
            (tag) => !tag.isMetadata && !excludedGroups.contains(tag.group),
          );
      const gap = ComicListStyle.gap;
      final width = constraints.maxWidth;
      final badgeSize = badge == null
          ? Size.zero
          : _measure(context, badge, ComicListStyle.tag, double.infinity, 1);
      final badgeWidth = badge == null
          ? 0.0
          : math.min(
              badgeSize.width + 2 * ComicListStyle.tagHorizontalPadding,
              footer == null ? width : width * 0.45,
            );
      final footerWidth =
          width - badgeWidth - (footer != null && badge != null ? gap : 0);
      final footerHeight = math.max(
        footer == null
            ? 0.0
            : _measure(
                context,
                footer,
                ComicListStyle.metadata,
                footerWidth,
                2,
              ).height,
        badge == null
            ? 0.0
            : badgeSize.height + 2 * ComicListStyle.tagVerticalPadding,
      );
      final titleHeight = _measure(
        context,
        entry.title,
        ComicListStyle.title,
        width,
        2,
      ).height;
      final subtitleHeight = subtitle == null
          ? 0.0
          : gap +
                _measure(
                  context,
                  subtitle,
                  ComicListStyle.subtitle,
                  width,
                  1,
                ).height;
      final reserved =
          titleHeight +
          subtitleHeight +
          (rating == null ? 0 : gap + ComicRatingStars.height) +
          (footerHeight == 0 ? 0 : gap + footerHeight);
      final tagHeight =
          _measure(
            context,
            '标签',
            ComicListStyle.tag,
            double.infinity,
            1,
          ).height +
          2 * ComicListStyle.tagVerticalPadding;
      final targetHeight = constraints.hasBoundedHeight
          ? constraints.maxHeight
          : 128.0;
      final tagLines = targetHeight - reserved - gap >= tagHeight * 2 + 4
          ? 2
          : 1;
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ComicListStyle.title,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: gap),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ComicListStyle.subtitle,
                ),
              ],
              if (hasTags) ...[
                const SizedBox(height: gap),
                IgnorePointer(
                  child: ComicTags(
                    comic: summary,
                    dense: true,
                    maxLines: tagLines,
                    excludedGroups: excludedGroups,
                  ),
                ),
              ],
              if (rating != null) ...[
                const SizedBox(height: gap),
                ComicRatingStars(rating: rating),
              ],
            ],
          ),
          if (footer != null || badge != null)
            Padding(
              padding: const EdgeInsets.only(top: gap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: footer == null
                        ? const SizedBox.shrink()
                        : Text(
                            footer,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ComicListStyle.metadata,
                          ),
                  ),
                  if (badge != null) ...[
                    if (footer != null) const SizedBox(width: gap),
                    SizedBox(
                      width: badgeWidth,
                      child: ComicSourceBadge(name: badge),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    },
  );

  static String? _nonempty(String? value) =>
      value?.trim().isNotEmpty == true ? value : null;
}

/// Fixed list typography. System text scaling is still applied by Flutter.
abstract final class ComicListStyle {
  static const title = TextStyle(
    fontSize: 14,
    height: 1.2,
    fontWeight: FontWeight.w500,
  );
  static const subtitle = TextStyle(fontSize: 12, height: 1.2);
  static const metadata = TextStyle(fontSize: 11, height: 1.2);
  static const tag = TextStyle(fontSize: 11, height: 1.15);
  static const tagHorizontalPadding = 6.0;
  static const tagVerticalPadding = 2.0;
  static const gap = 3.0;
}
