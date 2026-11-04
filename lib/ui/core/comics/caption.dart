import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';

/// Detail and horizontal-card metadata. Vertical rows have their own fixed style.
class ComicCaption extends StatelessWidget {
  const ComicCaption({super.key, required this.comic, this.showRating = true});
  final ComicSummary comic;
  final bool showRating;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (comic.subtitle?.isNotEmpty == true)
        Text(
          comic.subtitle!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (comic.rating case final rating? when showRating)
        Text(
          '${rating.value}/${rating.max}${rating.count == null ? '' : ' (${rating.count}人)'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );
}
