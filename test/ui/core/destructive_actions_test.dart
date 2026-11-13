import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/sources/source_action.dart';
import 'package:oho/ui/app_theme.dart';

Color? textColor(WidgetTester tester, String label) => tester
    .widget<RichText>(
      find
          .descendant(of: find.text(label), matching: find.byType(RichText))
          .first,
    )
    .text
    .style
    ?.color;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'delete is the last menu action and uses error color ($brightness)',
      (tester) async {
        final colors = ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: brightness,
        );
        const comic = ComicSummary(sourceId: 'site', id: 'one', title: 'First');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              comicAnnotationsProvider.overrideWithValue(
                ComicAnnotations(
                  favorites: const FavoritesSnapshot(),
                  history: const [],
                  loading: false,
                ),
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(colorScheme: colors),
              home: ComicListPage(
                title: 'Comics',
                entries: [
                  ComicListEntry(
                    id: 'one',
                    title: 'First',
                    summary: comic,
                    cover: const SizedBox(),
                    onOpen: () {},
                  ),
                ],
                onDelete: (_) async {},
                deleteTitle: (_) => 'Delete?',
                deleteMessage: '',
                onExport: (_) async {},
                onAddToFavorites: (_) async => true,
                onRefreshInformation: (_) async {},
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('多选'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('one')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('操作'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<PopupMenuItem<String>>(
                find.byType(PopupMenuItem<String>),
              )
              .map((item) => item.value),
          ['export', 'favorite', 'refreshInformation', 'delete'],
        );
        expect(textColor(tester, '删除'), colors.error);
      },
    );

    for (final enabled in [true, false]) {
      testWidgets(
        'destructive buttons preserve disabled styling ($brightness, $enabled)',
        (tester) async {
          final colors = ColorScheme.fromSeed(
            seedColor: Colors.pink,
            brightness: brightness,
          );
          final VoidCallback? onPressed = enabled ? () {} : null;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(colorScheme: colors),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      TextButton(
                        style: destructiveButtonStyle(context),
                        onPressed: onPressed,
                        child: const Text('Clear'),
                      ),
                      OutlinedButton(
                        style: destructiveButtonStyle(context),
                        onPressed: onPressed,
                        child: const Text('Remove'),
                      ),
                      FilledButton(
                        style: destructiveButtonStyle(context, filled: true),
                        onPressed: onPressed,
                        child: const Text('Delete'),
                      ),
                      IconButton(
                        style: destructiveButtonStyle(context),
                        onPressed: onPressed,
                        tooltip: 'Cancel task',
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(
            textColor(tester, 'Clear'),
            enabled ? colors.error : isNot(colors.error),
          );
          expect(
            textColor(tester, 'Remove'),
            enabled ? colors.error : isNot(colors.error),
          );
          expect(
            textColor(tester, 'Delete'),
            enabled ? colors.onError : isNot(colors.onError),
          );
          final icon = find.descendant(
            of: find.byTooltip('Cancel task'),
            matching: find.byType(Icon),
          );
          expect(
            IconTheme.of(tester.element(icon)).color,
            enabled ? colors.error : isNot(colors.error),
          );
          final material = tester.widget<Material>(
            find
                .descendant(
                  of: find.byType(FilledButton),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(material.color, enabled ? colors.error : isNot(colors.error));
        },
      );
    }

    testWidgets('logout uses ordinary styling ($brightness)', (tester) async {
      final colors = ColorScheme.fromSeed(
        seedColor: Colors.pink,
        brightness: brightness,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: colors),
          home: Scaffold(
            body: Column(
              children: [
                SourceAction(
                  setting: const {'role': 'login'},
                  onPressed: () {},
                ),
                SourceAction(
                  setting: const {'role': 'logout'},
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );
      final logout = find.byTooltip('注销');
      final icon = find.descendant(of: logout, matching: find.byType(Icon));
      expect(IconTheme.of(tester.element(icon)).color, isNot(colors.error));
      expect(textColor(tester, '注销'), isNot(colors.error));
      expect(textColor(tester, '登录'), isNot(colors.error));
    });
  }
}
