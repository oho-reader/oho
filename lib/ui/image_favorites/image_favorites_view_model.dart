import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/image_favorite.dart';

final imageFavoritesProvider = StreamProvider.autoDispose<List<ImageFavorite>>(
  (ref) => ref.watch(imageFavoritesRepositoryProvider).watch(),
  dependencies: [imageFavoritesRepositoryProvider],
);

final favoriteImageProvider = FutureProvider.autoDispose
    .family<Uint8List, ImageFavorite>(
      (ref, value) => ref.watch(imageFavoritesRepositoryProvider).image(value),
      dependencies: [imageFavoritesRepositoryProvider],
    );
