import 'package:material_ui/material_ui.dart';

/// Shared footer: contextual metadata on the left, source on the right.
class ComicSourceFooter extends StatelessWidget {
  const ComicSourceFooter({super.key, required this.name, this.metadata});

  final String name;
  final Widget? metadata;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (metadata == null) {
        return Align(
          alignment: Alignment.bottomRight,
          child: ComicSourceBadge(name: name),
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: name,
          style: DefaultTextStyle.of(context).style
              .merge(Theme.of(context).textTheme.labelMedium),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      final badgeWidth = (label.width.ceilToDouble() + 16).clamp(
        0.0,
        constraints.maxWidth,
      );
      label.dispose();
      final gap = (constraints.maxWidth - badgeWidth).clamp(0.0, 6.0);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: metadata!),
          SizedBox(width: gap),
          SizedBox(
            width: badgeWidth,
            child: ComicSourceBadge(name: name),
          ),
        ],
      );
    },
  );
}

/// Shared source label for comic lists.
class ComicSourceBadge extends StatelessWidget {
  const ComicSourceBadge({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onPrimaryContainer),
    ),
  );
}
