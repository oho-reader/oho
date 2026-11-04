import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/ui/shared/comic_list.dart';
import 'package:oho/ui/shared/library_metadata.dart';

void main() {
  testWidgets(
    'Returning from detail and rebuilding never replaces list content',
    (tester) async {
      final cache = ComicCache();
      const summary = ComicSummary(
        sourceId: 'source',
        id: 'a',
        title: 'list',
        tags: [ComicTag(kind: 'genre', name: 'list tag')],
      );
      final navigator = GlobalKey<NavigatorState>();
      var generation = 0;
      Widget page() => LibraryView(
        key: ValueKey(generation),
        builder: (context, metadata) {
          final entry = metadata.decorate([
            const ComicListEntry(
              id: 'a',
              title: 'list',
              summary: summary,
              cover: SizedBox(),
              onOpen: null,
            ),
          ]).single;
          return Scaffold(
            body: Text('${entry.title}|${entry.summary!.tags.single.name}'),
          );
        },
      );
      Widget app() => ProviderScope(
        overrides: [sharedComicCacheProvider.overrideWithValue(cache)],
        child: MaterialApp(navigatorKey: navigator, home: page()),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('list|list tag'), findsOneWidget);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('detail route')),
        ),
      );
      await tester.pumpAndSettle();
      cache.rememberDetails(summary.sourceId, {
        'id': 'a',
        'title': 'detail',
        'tags': [
          {'kind': 'author', 'name': 'detail author'},
        ],
      });
      await tester.pump();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('list|list tag'), findsOneWidget);
      // A fresh decoration must also keep the original snapshot.
      generation++;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('list|list tag'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(cache.close);
    },
  );
}
