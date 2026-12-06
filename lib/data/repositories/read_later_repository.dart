import 'package:oho/data/stores/read_later_store.dart';
import 'package:oho/domain/comic.dart';

/// A persistent reading queue, independent of favorites and reading history.
class ReadLaterRepository {
  ReadLaterRepository(this._store);
  final ReadLaterStore _store;

  Stream<List<ComicSummary>> watch() => _store.watch();
  Stream<Set<String>> watchKeys() => _store.watchKeys();
  Future<void> add(ComicSummary comic) => _store.add(comic);
  Future<void> delete(Iterable<ComicIdentity> comics) => _store.delete(comics);
}
