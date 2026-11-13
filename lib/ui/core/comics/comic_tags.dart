import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

class TagPill extends StatelessWidget {
  const TagPill({
    super.key,
    required this.text,
    this.index = 0,
    this.onPressed,
    this.compact = true,
    this.neutral = false,
    this.originalText,
    this.dense = false,
  });
  final String text;
  final int index;
  final VoidCallback? onPressed;
  final bool compact;
  final bool neutral;
  final String? originalText;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final palette = [
      (colors.primaryContainer, colors.onPrimaryContainer),
      (colors.secondaryContainer, colors.onSecondaryContainer),
      (colors.tertiaryContainer, colors.onTertiaryContainer),
    ];
    final color = neutral
        ? (colors.surfaceContainer, colors.onSurface)
        : palette[index % palette.length];
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style:
          (dense
                  ? ComicListStyle.tag
                  : compact
                  ? Theme.of(context).textTheme.labelMedium
                  : Theme.of(context).textTheme.bodyMedium)
              ?.copyWith(color: color.$2),
    );
    return Material(
      color: color.$1,
      borderRadius: BorderRadius.circular(dense ? 6 : 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        onLongPress: originalText == null
            ? null
            : () async {
                try {
                  await Clipboard.setData(ClipboardData(text: originalText!));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('已复制')));
                  }
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text('复制失败：$error')));
                  }
                }
              },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: dense
                ? ComicListStyle.tagHorizontalPadding
                : compact
                ? 9
                : 12,
            vertical: dense
                ? ComicListStyle.tagVerticalPadding
                : compact
                ? 4
                : 6,
          ),
          child: label,
        ),
      ),
    );
  }
}

/// Same theme-derived pills in every comic list and detail metadata group.
class ComicTags extends StatelessWidget {
  const ComicTags({
    super.key,
    required this.items,
    this.labels,
    this.onOpen,
    this.canOpen,
    this.originalGroupLabel,
    this.compact = true,
    this.colorIndex,
    this.groupLabel,
    this.dense = false,
    this.maxLines = 2,
  }) : assert(groupLabel == null || !compact),
       assert(maxLines > 0);
  final List<ComicDisplayEntry> items;
  final List<String>? labels;
  final ValueChanged<ComicDisplayEntry>? onOpen;
  final bool Function(ComicDisplayEntry)? canOpen;
  final String? originalGroupLabel;
  final bool compact;
  final int? colorIndex;
  final String? groupLabel;
  final bool dense;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final tags = items;
    final labels = this.labels ?? [for (final item in tags) item.text!];
    assert(labels.length == tags.length);
    final groups = tags.map((item) => item.fieldId).toSet().toList();
    final pills = <Widget>[
      for (final (tagIndex, tag) in tags.indexed)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: TagPill(
            text: labels[tagIndex],
            originalText: tag.text,
            index: colorIndex ?? groups.indexOf(tag.fieldId),
            compact: groupLabel == null,
            dense: dense,
            neutral: groupLabel != null,
            onPressed: onOpen != null && (canOpen?.call(tag) ?? true)
                ? () => onOpen!(tag)
                : null,
          ),
        ),
    ];
    if (!compact) {
      return Wrap(
        spacing: groupLabel == null ? 4 : 8,
        runSpacing: groupLabel == null ? 4 : 6,
        children: [
          if (groupLabel != null)
            TagPill(
              text: groupLabel!,
              originalText: originalGroupLabel ?? groupLabel,
              index: colorIndex ?? 0,
              compact: false,
            ),
          ...pills,
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final visible = <Widget>[];
        final style = DefaultTextStyle.of(context).style.merge(
          dense ? ComicListStyle.tag : Theme.of(context).textTheme.labelMedium,
        );
        var row = 1;
        var usedWidth = 0.0;
        for (var index = 0; index < tags.length; index++) {
          final painter = TextPainter(
            text: TextSpan(text: labels[index], style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            locale: Localizations.maybeLocaleOf(context),
            maxLines: 1,
          )..layout();
          final width = math.min(
            math.min(180.0, constraints.maxWidth),
            painter.width.ceilToDouble() +
                (dense ? 2 * ComicListStyle.tagHorizontalPadding : 18),
          );
          painter.dispose();
          final gap = usedWidth == 0 ? 0.0 : 4.0;
          if (usedWidth + gap + width > constraints.maxWidth) {
            if (++row > maxLines) break;
            usedWidth = 0;
          }
          usedWidth += (usedWidth == 0 ? 0 : 4) + width;
          visible.add(SizedBox(width: width, child: pills[index]));
        }
        return Wrap(spacing: 4, runSpacing: 4, children: visible);
      },
    );
  }
}
