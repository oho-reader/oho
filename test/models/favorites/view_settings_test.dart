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
  test(
    'View settings round trip including an explicitly empty state filter',
    () {
      const settings = FavoriteViewSettings(
        grid: true,
        states: {},
        sort: FavoriteSort.custom,
        ascending: true,
        remoteSort: 'server-title',
      );
      final restored = FavoriteViewSettings.decode(settings.encode());
      expect(restored.grid, isTrue);
      expect(restored.states, isEmpty);
      expect(restored.sort, FavoriteSort.custom);
      expect(restored.ascending, isTrue);
      expect(restored.remoteSort, 'server-title');
    },
  );
}
