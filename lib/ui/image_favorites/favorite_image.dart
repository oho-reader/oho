import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/ui/image_favorites/image_favorites_view_model.dart';

class FavoriteImage extends ConsumerWidget {
  const FavoriteImage({
    super.key,
    required this.value,
    this.fit = BoxFit.contain,
  });
  final ImageFavorite value;
  final BoxFit fit;

  Widget _placeholder(Widget child) =>
      AspectRatio(aspectRatio: 1, child: Center(child: child));

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(favoriteImageProvider(value))
      .when(
        loading: () => _placeholder(const CircularProgressIndicator()),
        error: (_, _) => _placeholder(
          IconButton(
            tooltip: '重试',
            onPressed: () => ref.invalidate(favoriteImageProvider(value)),
            icon: const Icon(Icons.broken_image_outlined),
          ),
        ),
        data: (bytes) => Image(
          image: comicImageProvider(bytes),
          width: double.infinity,
          fit: fit,
          errorBuilder: (_, _, _) =>
              _placeholder(const Icon(Icons.broken_image_outlined)),
        ),
      );
}
