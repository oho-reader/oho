import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';

/// Canonical source observations, separate from response-local projections.
class ComicSnapshotRepository {
  ComicSnapshotRepository(this._store);
  final ComicSnapshotsStore _store;
  static int _sequence = DateTime.now().microsecondsSinceEpoch;
  int beginRequest() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return _sequence = now > _sequence ? now : _sequence + 1;
  }

  Future<void> saveDisplay(String source, Map<String, Object?> display) =>
      _store.saveDisplay(source, display);
  Future<Map<String, Map<String, Object?>>> loadDisplays() async {
    final latest = await _store.latestSequence();
    if (latest > _sequence) _sequence = latest;
    return _store.displays();
  }

  Future<ComicSummary?> load(ComicIdentity identity) => _store.load(identity);

  Future<void> observe(
    String source,
    Map<String, Object?> comic,
    int requestSequence,
  ) async {
    if (comic['observed'] == false) return;
    await _store.observe(source, comic, requestSequence);
  }

  Future<void> observeResult(
    String source,
    String method,
    Object? result,
    int requestSequence,
  ) async {
    if (result is! Map) return;
    final batch = <Map<String, Object?>>[];
    void collect(Object? value) {
      if (value is Map && value['observed'] != false) {
        batch.add(Map<String, Object?>.from(value));
      }
    }

    switch (method) {
      case 'getComic':
        collect(result);
      case 'getHome':
        for (final section in result['sections'] as List? ?? const []) {
          for (final item in (section as Map)['comics'] as List? ?? const []) {
            collect(item);
          }
        }
      case 'getRecommendations':
      case 'search':
      case 'getList':
      case 'getFavoriteComics':
        for (final item in result['items'] as List? ?? const []) {
          collect(item);
        }
    }
    if (batch.isEmpty) return;
    await _store.observeMany(source, batch, requestSequence);
  }
}
