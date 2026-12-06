import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/images/favorite_images.dart';
import 'package:oho/data/stores/image_favorites_store.dart';
import 'package:oho/domain/image_favorite.dart';

class ImageFavoritesRepository {
  ImageFavoritesRepository(this._store, this._files, this._comics);
  final ImageFavoritesStore _store;
  final FavoriteImages _files;
  final ComicRepository _comics;
  Future<void> _pending = Future.value();
  final _loads = <String, Future<Uint8List>>{};
  Future<void> get saved => _pending;
  int _active = 0;
  final _waiting = Queue<Completer<void>>();

  Future<void> _acquire() async {
    if (_active < 2) {
      _active++;
      return;
    }
    final ready = Completer<void>();
    _waiting.add(ready);
    await ready.future;
  }

  void _release() {
    if (_waiting.isEmpty) {
      _active--;
    } else {
      _waiting.removeFirst().complete();
    }
  }

  bool _prunedOnce = false;

  Stream<List<ImageFavorite>> watch() => _store.watch().map((values) {
    if (!_prunedOnce) {
      _prunedOnce = true;
      unawaited(
        _serialize(() => _files.retain(values.map((v) => v.key).toSet())),
      );
    }
    return values;
  });
  Future<bool> contains(ImageFavorite value) => _store.contains(value.key);
  Future<void> prune() => _serialize(() async {
    final retained = await _store.watch().first;
    await _files.retain(retained.map((v) => v.key).toSet());
  });

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> add(ImageFavorite value, Future<Uint8List> Function() read) =>
      _serialize(() async {
        if (value.comic.sourceId == 'local') throw StateError('本地导入漫画不支持图片收藏');
        if (await contains(value)) return;
        final bytes = await read();
        final image = await decodeComicImage(bytes);
        image.dispose();
        await _files.save(value.key, bytes);
        try {
          await _store.add(value);
        } catch (_) {
          await _files.remove(value.key);
          rethrow;
        }
      });

  Future<void> remove(ImageFavorite value) => _serialize(() async {
    await _store.remove(value.key);
    await _files.remove(value.key);
  });

  /// Restored references resolve through the source, never through stale URLs.
  Future<Uint8List> image(ImageFavorite value) => _loads.putIfAbsent(
    value.key,
    () async {
      var acquired = false;
      try {
        final cached = await _files.read(value.key);
        if (cached != null) return cached;
        await _acquire();
        acquired = true;
        if (!await contains(value)) throw StateError('图片收藏已移除');
        final chapter = await _comics.chapter(
          value.comic.identity,
          value.chapterId,
        );
        if (value.pageIndex >= chapter.pageCount) throw StateError('收藏的图片已不可用');
        final bytes = await chapter.readPage(value.pageIndex);
        final decoded = await decodeComicImage(bytes);
        decoded.dispose();
        await _serialize(() async {
          // Deletion wins over a late download.
          if (await contains(value)) await _files.save(value.key, bytes);
        });
        return bytes;
      } finally {
        if (acquired) _release();
        _loads.remove(value.key);
      }
    },
  );
}
