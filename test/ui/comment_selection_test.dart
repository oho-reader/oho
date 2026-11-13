import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/preferences/comment_filter_preferences.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comic_comments_page.dart';

import '../helpers/memory_preferences.dart';

class _Comments extends ComicRepository {
  @override
  Future<ComicCommentPage> comments(
    ComicIdentity comic,
    int page, {
    String? commentId,
  }) async => ComicCommentPage({
    'totalPages': 1,
    'items': [
      {
        'id': 'comment',
        'author': 'Reader',
        'content': 'Copy any part of this comment',
      },
    ],
  });
}

void main() {
  for (final replies in [false, true]) {
    testWidgets(
      '${replies ? 'reply' : 'comment'} content supports copying a selection',
      (tester) async {
        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });
        final filters = CommentFilterPreferences(store: MemoryPreferences());
        addTearDown(filters.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              comicRepositoryProvider.overrideWithValue(_Comments()),
              commentFilterPreferencesProvider.overrideWith(
                (ref) async => filters,
              ),
            ],
            child: MaterialApp(
              home: ComicCommentsPage(
                comic: const ComicIdentity('site', 'comic'),
                parent: replies
                    ? ComicComment({
                        'id': 'parent',
                        'author': 'Parent',
                        'content': 'Original comment',
                      })
                    : null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final selectable = find.widgetWithText(
          SelectableText,
          'Copy any part of this comment',
        );
        expect(selectable, findsOneWidget);
        await tester.longPress(selectable);
        await tester.pumpAndSettle();
        final editable = tester.state<EditableTextState>(
          find.descendant(of: selectable, matching: find.byType(EditableText)),
        );
        editable.widget.controller.selection = const TextSelection(
          baseOffset: 5,
          extentOffset: 13,
        );
        editable.copySelection(SelectionChangedCause.toolbar);
        await tester.pump();
        expect(copiedText, 'any part');
      },
    );
  }
}
