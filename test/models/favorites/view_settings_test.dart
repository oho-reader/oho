import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/favorites/view_settings.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/reader/reader.dart';

void main() {
  HistoryEntry history(bool completed) => HistoryEntry(
    identity: const ComicIdentity('source', 'comic'),
    chapterId: 'chapter',
    title: 'Chapter',
    pageCount: 10,
    position: ReadingPosition(
      pageIndex: completed ? 9 : 2,
      completed: completed,
    ),
    lastReadAt: DateTime.utc(2026),
  );
  test(
    'Checkbox states partition missing, unfinished and completed progress',
    () {
      for (final state in FavoriteReadState.values) {
        final settings = FavoriteViewSettings(states: {state});
        expect(settings.includes(null), state == FavoriteReadState.unread);
        expect(
          settings.includes(history(false)),
          state == FavoriteReadState.unfinished,
        );
        expect(
          settings.includes(history(true)),
          state == FavoriteReadState.completed,
        );
      }
      const none = FavoriteViewSettings(states: {});
      expect(none.includes(null), isFalse);
      expect(none.includes(history(true)), isFalse);
    },
  );
  test('Custom is the default when no sorting is configured', () {
    expect(const FavoriteViewSettings().sort, FavoriteSort.custom);
    expect(FavoriteViewSettings.decode(null).sort, FavoriteSort.custom);
    expect(FavoriteViewSettings.decode('{}').sort, FavoriteSort.custom);
  });

  test('Every combined sorting option survives persistence', () {
    for (final sort in FavoriteSort.values) {
      final settings = FavoriteViewSettings(sort: sort);
      expect(FavoriteViewSettings.decode(settings.encode()).sort, sort);
      expect(settings.encode(), isNot(contains('ascending')));
    }
  });

  test(
    'View settings round trip including an explicitly empty state filter',
    () {
      const settings = FavoriteViewSettings(
        states: {},
        sort: FavoriteSort.custom,
        remoteSort: 'server-title',
      );
      final restored = FavoriteViewSettings.decode(settings.encode());
      expect(settings.encode(), isNot(contains('grid')));
      expect(restored.states, isEmpty);
      expect(restored.sort, FavoriteSort.custom);
      expect(restored.remoteSort, 'server-title');
    },
  );
}
