import 'package:oho/data/stores/following_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/following.dart';

class FollowingRepository {
  FollowingRepository(this._store);
  final FollowingStore _store;

  Stream<List<FollowingEntry>> watch() => _store.watch();
  Stream<Set<String>> watchKeys() => _store.watchKeys();

  Future<void> add(ComicSummary comic, List<ChapterInfo> chapters) =>
      _store.add(
        FollowingEntry(
          comic: comic,
          addedAt: DateTime.now().microsecondsSinceEpoch,
          known: chapters.map((chapter) => chapter.id).toSet(),
        ),
      );

  Future<void> delete(ComicIdentity comic) => _store.delete(comic);

  Future<void> observe(ComicSummary comic, List<ChapterInfo> chapters) =>
      _store.update(comic.identity, (entry) => entry.observe(comic, chapters));

  Future<void> opened(ComicIdentity comic, String chapterId) =>
      _store.update(comic, (entry) => entry.open(chapterId));
}
