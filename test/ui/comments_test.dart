import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comic_comments_page.dart';
import 'package:oho/data/preferences/comment_filter_preferences.dart';

import '../helpers/memory_preferences.dart';

const _comic = ComicIdentity('site', 'comic');
final _pixel = image.encodePng(image.Image(width: 1, height: 1));

class _CommentRepository extends ComicRepository {
  final avatar = Completer<Uint8List>();

  @override
  Future<ComicCommentPage> comments(
    ComicIdentity comic,
    int page, {
    String? commentId,
  }) async => ComicCommentPage({
    'totalPages': 1,
    'items': [
      {
        'id': 'with-avatar',
        'author': 'With avatar',
        'content': 'First body',
        'timeText': 'First time',
        'avatarUrl': 'https://example.com/avatar.png',
      },
      {
        'id': 'without-avatar',
        'author': 'Without avatar',
        'content': 'Second body',
        'timeText': 'Second time',
      },
      {
        'id': 'empty-avatar',
        'author': 'Empty avatar',
        'content': 'Third body',
        'timeText': 'Third time',
        'avatarUrl': '',
      },
    ],
  });

  @override
  Future<Uint8List> sourceImage(String sourceId, String url) {
    if (url.isEmpty) throw StateError('Empty avatar must not be requested');
    return avatar.future;
  }
}

Future<void> _mount(
  WidgetTester tester,
  _CommentRepository repository, {
  ComicComment? parent,
  CommentFilterPreferences? filters,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        comicRepositoryProvider.overrideWithValue(repository),
        preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        if (filters != null)
          commentFilterPreferencesProvider.overrideWith((ref) async => filters),
      ],
      child: MaterialApp(
        home: ComicCommentsPage(comic: _comic, parent: parent),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _settleAvatar(WidgetTester tester) async {
  await tester.pumpAndSettle();
  final images = find.byType(Image);
  if (images.evaluate().isEmpty) return;
  await tester.runAsync(
    () => precacheImage(
      tester.widget<Image>(images).image,
      tester.element(images),
      onError: (_, _) {},
    ),
  );
  await tester.pumpAndSettle();
}

void _expectAligned(WidgetTester tester) {
  for (final labels in [
    ['With avatar', 'Without avatar', 'Empty avatar'],
    ['First time', 'Second time', 'Third time'],
    ['First body', 'Second body', 'Third body'],
  ]) {
    for (final label in labels) {
      expect(tester.getTopLeft(find.text(label)).dx, 68);
    }
  }
  for (final element in find.byIcon(Icons.person_outline).evaluate()) {
    final placeholder = find.ancestor(
      of: find.byWidget(element.widget),
      matching: find.byType(ClipOval),
    );
    expect(tester.getSize(placeholder), const Size(40, 40));
  }
}

void main() {
  for (final replies in [false, true]) {
    testWidgets(
      'opens settings and toggles filtering on ${replies ? 'replies' : 'comments'}',
      (tester) async {
        final filters = CommentFilterPreferences(store: MemoryPreferences());
        addTearDown(filters.dispose);
        await filters.add('body');
        await _mount(
          tester,
          _CommentRepository(),
          filters: filters,
          parent: replies
              ? ComicComment({
                  'id': 'parent',
                  'author': 'Parent author',
                  'content': 'Parent body',
                })
              : null,
        );
        expect(find.text('First body'), findsNothing);
        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        expect(find.text('评论设置'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('过滤规则')).dy,
          lessThan(tester.getTopLeft(find.text('过滤')).dy),
        );
        expect(find.text('已过滤 3 项'), findsOneWidget);
        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        expect(find.text('未启用过滤'), findsNothing);
        expect(find.text('已过滤 3 项'), findsNothing);
        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        expect(find.text('已过滤 3 项'), findsOneWidget);
        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('First body'), findsOneWidget);
        if (replies) expect(find.text('Parent body'), findsOneWidget);

        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('过滤规则'));
        await tester.pumpAndSettle();
        expect(find.text('评论过滤'), findsOneWidget);
        expect(find.text('body'), findsOneWidget);
        await tester.tap(find.byTooltip('删除关键词'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('First body'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('immediately filters loaded replies and their parent body', (
    tester,
  ) async {
    final filters = CommentFilterPreferences(store: MemoryPreferences());
    addTearDown(filters.dispose);
    final repository = _CommentRepository();
    await _mount(
      tester,
      repository,
      filters: filters,
      parent: ComicComment({
        'id': 'parent',
        'author': 'Parent author',
        'content': 'Parent body',
      }),
    );
    await filters.add('body');
    await tester.pumpAndSettle();
    expect(find.text('First body'), findsNothing);
    expect(find.text('Second body'), findsNothing);
    expect(find.text('Parent body'), findsNothing);
    await filters.remove(0);
    await tester.pumpAndSettle();
    expect(find.text('First body'), findsOneWidget);
    expect(find.text('Parent body'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reserves aligned avatar slots while loading and after success', (
    tester,
  ) async {
    final repository = _CommentRepository();
    await _mount(tester, repository);

    _expectAligned(tester);
    expect(find.byIcon(Icons.person_outline), findsNWidgets(3));

    repository.avatar.complete(_pixel);
    await _settleAvatar(tester);

    _expectAligned(tester);
    expect(find.byIcon(Icons.person_outline), findsNWidgets(2));
    expect(find.byType(Image), findsOneWidget);
    expect(tester.getSize(find.byType(Image)), const Size(40, 40));
    expect(tester.takeException(), isNull);
  });

  for (final invalidBytes in [false, true]) {
    testWidgets(
      'keeps default avatars after ${invalidBytes ? 'decoding' : 'loading'} fails',
      (tester) async {
        final repository = _CommentRepository();
        await _mount(tester, repository);
        if (invalidBytes) {
          repository.avatar.complete(Uint8List.fromList([0, 1, 2]));
        } else {
          repository.avatar.completeError(StateError('Image unavailable'));
        }
        await _settleAvatar(tester);

        _expectAligned(tester);
        expect(find.byIcon(Icons.person_outline), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('aligns a parent comment with replies without avatars', (
    tester,
  ) async {
    final repository = _CommentRepository();
    await _mount(
      tester,
      repository,
      parent: ComicComment({
        'id': 'parent',
        'author': 'Parent author',
        'content': 'Parent body',
      }),
    );

    _expectAligned(tester);
    expect(tester.getTopLeft(find.text('Parent author')).dx, 68);
    expect(tester.getTopLeft(find.text('Parent body')).dx, 68);
    expect(find.byIcon(Icons.person_outline), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });
}
