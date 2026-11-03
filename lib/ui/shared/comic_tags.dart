import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../search/search_page.dart';
import '../category/category_list_page.dart';
import '../../models/categories/categories.dart';
import 'comic_list_style.dart';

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
                : 16,
            vertical: dense
                ? ComicListStyle.tagVerticalPadding
                : compact
                ? 4
                : 8,
          ),
          child: label,
        ),
      ),
    );
  }
}

/// Same theme-derived pills in every comic list and detail metadata group.
class ComicTags extends ConsumerWidget {
  const ComicTags({
    super.key,
    required this.comic,
    this.compact = true,
    this.colorIndex,
    this.groupLabel,
    this.dense = false,
    this.maxLines = 2,
    this.excludedGroups = const {},
    this.includeMetadata = false,
  }) : assert(groupLabel == null || !compact),
       assert(maxLines > 0);
  final ComicSummary comic;
  final bool compact;
  final int? colorIndex;
  final String? groupLabel;
  final bool dense;
  final int maxLines;
  final Set<String> excludedGroups;
  final bool includeMetadata;

  Future<void> _open(BuildContext context, WidgetRef ref, ComicTag tag) async {
    if (tag.isMetadata) return;
    try {
      final target = tag.listTarget;
      if (target != null) {
        final catalog = await ref.read(categoryCatalogProvider.future);
        final source = catalog?.entries
            .where((entry) => entry.id == comic.sourceId)
            .firstOrNull;
        if (source == null || !context.mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CategoryListPage(
              entry: CategoryEntry(source, tag.name, target),
            ),
          ),
        );
        return;
      }
      final query = tag.searchQuery;
      if (query == null || query.trim().isEmpty) return;
      final search = await ref.read(searchCatalogProvider.future);
      if (search?.entries.any((s) => s.id == comic.sourceId) != true ||
          !context.mounted) {
        return;
      }
      search!.select(comic.sourceId);
      search.record(query);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SearchResultsPage(initialQuery: query),
        ),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法打开标签：$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourceCatalogProvider)?.model;
    final translation = ref.watch(tagTranslationProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([sources, translation]),
      builder: (context, _) => _build(context, ref),
    );
  }

  Widget _build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourceCatalogProvider)?.model;
    final translation = ref.watch(tagTranslationProvider);
    final tagSystem = sources?.tagSystem(comic.sourceId);
    final tags = [
      for (final tag in comic.tags)
        if ((includeMetadata || !tag.isMetadata) &&
            !excludedGroups.contains(tag.group))
          tag,
    ];
    final labels = [
      for (final tag in tags)
        translation?.label(tag, tagSystem: tagSystem) ?? tag.name,
    ];
    final translatedGroup = groupLabel == null
        ? null
        : translation?.groupLabel(groupLabel!, tags, tagSystem: tagSystem) ??
              groupLabel;
    final canSearch =
        sources?.searchable.any((s) => s.id == comic.sourceId) == true;
    final canList =
        sources?.categorySources.any((source) => source.id == comic.sourceId) ==
        true;
    final groups = comic.tagGroups.keys.toList();
    final pills = <Widget>[
      for (final (tagIndex, tag) in tags.indexed)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: TagPill(
            text: labels[tagIndex],
            originalText: tag.name,
            index: colorIndex ?? groups.indexOf(tag.group ?? '标签'),
            compact: groupLabel == null,
            dense: dense,
            neutral: groupLabel != null,
            onPressed:
                !tag.isMetadata &&
                    ((canList && tag.listTarget != null) ||
                        (canSearch &&
                            tag.searchQuery?.trim().isNotEmpty == true))
                ? () => _open(context, ref, tag)
                : null,
          ),
        ),
    ];
    if (!compact) {
      return Wrap(
        spacing: groupLabel == null ? 4 : 8,
        runSpacing: groupLabel == null ? 4 : 8,
        children: [
          if (groupLabel != null)
            TagPill(
              text: translatedGroup!,
              originalText: groupLabel,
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
