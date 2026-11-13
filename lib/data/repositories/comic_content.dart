import 'package:oho/data/services/database/comic_snapshots.dart';
import 'package:oho/domain/comic.dart';

/// Canonical source observations, separate from response-local projections.
class ComicContentRepository {
  ComicContentRepository(this._store);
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

  Future<ComicSummary?> load(ComicIdentity identity) async {
    final json = await _store.load(identity.source, identity.id);
    return json == null ? null : ComicSummary.fromJson(identity.source, json);
  }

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
    Future<void> comic(Object? value) async {
      if (value is Map) {
        await observe(
          source,
          Map<String, Object?>.from(value),
          requestSequence,
        );
      }
    }

    switch (method) {
      case 'getComic':
        for (final related in result['related'] as List? ?? const []) {
          await comic(related);
        }
        // The primary detail owns ties within this response if a source also
        // includes that identity among its recommendations.
        await comic(result);
      case 'getHome':
        for (final section in result['sections'] as List? ?? const []) {
          for (final item in (section as Map)['comics'] as List? ?? const []) {
            await comic(item);
          }
        }
      case 'search':
      case 'getList':
      case 'getFavoriteComics':
        for (final item in result['items'] as List? ?? const []) {
          await comic(item);
        }
    }
  }
}
