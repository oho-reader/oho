import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';

/// Five stars with continuous fractional fill, independent of the source scale.
class ComicRatingStars extends StatelessWidget {
  const ComicRatingStars({super.key, required this.rating});

  final ComicRating rating;
  static const height = 16.0;

  double get stars => (rating.value / rating.max * 5).clamp(0.0, 5.0);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '评分 ${stars.toStringAsFixed(1)} / 5',
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: FittedBox(
            alignment: AlignmentDirectional.centerStart,
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < 5; index++)
                  SizedBox(
                    width: height,
                    height: height,
                    child: Stack(
                      children: [
                        Icon(
                          Icons.star_border,
                          size: height,
                          color: colors.onSurfaceVariant,
                        ),
                        ClipRect(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: (stars - index).clamp(0.0, 1.0),
                            child: Icon(
                              Icons.star,
                              size: height,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
