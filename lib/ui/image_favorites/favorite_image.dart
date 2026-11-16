import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/images/cached_comic_image.dart';
import 'package:oho/domain/image_favorite.dart';

class FavoriteImage extends ConsumerStatefulWidget {
  const FavoriteImage({
    super.key,
    required this.value,
    this.fit = BoxFit.contain,
    this.thumbnail = false,
  });
  final ImageFavorite value;
  final BoxFit fit;
  final bool thumbnail;

  @override
  ConsumerState<FavoriteImage> createState() => _FavoriteImageState();
}

class _FavoriteImageState extends ConsumerState<FavoriteImage> {
  int _attempt = 0;

  Widget _placeholder(Widget child) =>
      AspectRatio(aspectRatio: 1, child: Center(child: child));

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(imageFavoritesRepositoryProvider);
    final value = widget.value;
    final provider = CachedComicImage(
      cacheKey: (repository, value.key, value.addedAt.microsecondsSinceEpoch),
      read: () => repository.image(value),
      thumbnail: widget.thumbnail,
    );
    return Image(
      key: ValueKey(_attempt),
      image: provider,
      width: double.infinity,
      fit: widget.fit,
      frameBuilder: (_, child, frame, synchronous) =>
          synchronous || frame != null
          ? child
          : _placeholder(const CircularProgressIndicator()),
      errorBuilder: (_, _, _) => _placeholder(
        IconButton(
          tooltip: '重试',
          onPressed: () async {
            await provider.evict();
            if (mounted) setState(() => _attempt++);
          },
          icon: const Icon(Icons.broken_image_outlined),
        ),
      ),
    );
  }
}
