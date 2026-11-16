import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'comic', title: 'Comic');
const _longTitle =
    'Chapter 123: A very long chapter title with enough words to wrap across '
    'multiple lines so the full name cannot fit inside a chapter button';

class _Chapter implements ChapterContent {
  @override
  String get title => 'Opened short chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async =>
      throw StateError('Image unavailable');
}

class _ReaderSettings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings();
}

class _OfflineDownloads implements DownloadRepository {
  @override
  ChapterDirectory directory(ComicIdentity comic) => _Comics().directory(comic);

  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) => [
    ChapterDownloadInfo(
      'download',
      _comic,
      const ChapterInfo(id: 'short', title: 'Short title', order: 1),
      1,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Comics extends ComicRepository {
  _Comics({this.offline = false, this.detailSubtitle})
    : super(downloads: offline ? _OfflineDownloads() : null);
  bool offline;
  final String? detailSubtitle;

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    if (chapterId != 'short') throw StateError('Unexpected chapter');
    return _Chapter();
  }

  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async {
    if (offline) {
      throw const SourceException('requestFailed', 'Source unavailable');
    }
    return ComicDetails(
      summary,
      detailSubtitle: detailSubtitle,
      chapters: const [
        ChapterInfo(id: 'long', title: _longTitle, order: 0),
        ChapterInfo(id: 'short', title: 'Short title', order: 1),
      ],
    );
  }

  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory(
        (_) async => {
          'items': [
            {'id': 'long', 'title': _longTitle, 'order': 0},
            {'id': 'short', 'title': 'Short title', 'order': 1},
          ],
          'nextCursor': null,
        },
      );
}

Future<void> _mount(
  WidgetTester tester, {
  bool offline = false,
  bool annotated = false,
  String? detailSubtitle,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        comicRepositoryProvider.overrideWithValue(
          _Comics(offline: offline, detailSubtitle: detailSubtitle),
        ),
        readerSettingsProvider.overrideWith(_ReaderSettings.new),
        if (annotated) ...[
          downloadedChapterIdsProvider(_comic.identity.key)
              .overrideWith((ref) => {'short'}),
          historyEntriesProvider.overrideWith(
            (ref) => Stream.value([
              HistoryEntry(
                identity: _comic.identity,
                chapterId: 'short',
                chapterNumber: 2,
                hasMultipleChapters: true,
                title: 'Short title',
                pageCount: 1,
                position: const ReadingPosition(pageIndex: 0),
                lastReadAt: DateTime(2026),
              ),
            ]),
          ),
        ],
      ],
      child: const MaterialApp(home: ComicDetailPage(summary: _comic)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _titleParagraphs(String title) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == title,
);

void main() {
  testWidgets(
    'detail renders an optional alternate title below its main title',
    (tester) async {
      await _mount(tester, detailSubtitle: 'Alternate title');
      expect(
        find.widgetWithText(SelectableText, 'Alternate title'),
        findsOneWidget,
      );
      expect(
        tester
            .getTopLeft(find.widgetWithText(SelectableText, 'Alternate title'))
            .dy,
        greaterThan(
          tester.getTopLeft(find.widgetWithText(SelectableText, 'Comic')).dy,
        ),
      );
    },
  );

  testWidgets('detail without an alternate title has no subtitle', (
    tester,
  ) async {
    await _mount(tester);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.widgetWithText(SelectableText, 'Comic'), findsOneWidget);
  });

  testWidgets('chapter buttons do not highlight downloads or reading history', (
    tester,
  ) async {
    await _mount(tester, annotated: true);
    final buttons = [
      for (final id in ['long', 'short'])
        tester.widget<TextButton>(
          find.descendant(
            of: find.byKey(ValueKey(id)),
            matching: find.byType(TextButton),
          ),
        ),
    ];
    for (final id in ['long', 'short']) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(id)),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );
    }
    expect(
      buttons[0].style!.backgroundColor!.resolve({}),
      buttons[1].style!.backgroundColor!.resolve({}),
    );
    expect(
      buttons[0].style!.foregroundColor!.resolve({}),
      buttons[1].style!.foregroundColor!.resolve({}),
    );
  });

  testWidgets('detail failure shows an error, not downloaded content', (
    tester,
  ) async {
    await _mount(tester, offline: true);
    expect(find.textContaining('信息加载失败'), findsOneWidget);
    expect(find.text('开始阅读'), findsNothing);
    expect(find.byKey(const ValueKey('short')), findsNothing);
    expect(find.text('相关推荐'), findsNothing);
    expect(find.byTooltip('重试在线加载'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed reload hides previously successful details', (
    tester,
  ) async {
    await _mount(tester);
    expect(find.text('开始阅读'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ComicDetailPage)),
    );
    final controller = container.read(comicDetailViewModelProvider(_comic));
    (controller.catalog as _Comics).offline = true;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('信息加载失败'), findsOneWidget);
    expect(find.text('开始阅读'), findsNothing);
    expect(find.byKey(const ValueKey('short')), findsNothing);
    expect(controller.ready, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short chapter titles also support long press', (tester) async {
    await _mount(tester);
    await tester.longPress(find.byKey(const ValueKey('short')));
    await tester.pumpAndSettle();
    expect(_titleParagraphs('Short title'), findsNWidgets(2));
    expect(find.byType(ReaderPage), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(_titleParagraphs('Short title'), findsOneWidget);
  });

  testWidgets('a short tap still opens the selected chapter', (tester) async {
    await _mount(tester);
    await tester.tap(find.byKey(const ValueKey('short')));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(
      tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
      'Opened short chapter',
    );
    expect(_titleParagraphs('Short title'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(find.text('打开中…'), findsNothing);
    final readButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '开始阅读'),
    );
    expect(readButton.onPressed, isNotNull);
    expect(
      tester
          .widget<TextButton>(
            find.descendant(
              of: find.byKey(const ValueKey('short')),
              matching: find.byType(TextButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('long press reveals the full chapter title without navigating', (
    tester,
  ) async {
    await _mount(tester);
    final button = find.byKey(const ValueKey('long'));
    final label = tester.renderObject<RenderParagraph>(
      _titleParagraphs(_longTitle),
    );
    expect(label.didExceedMaxLines, isTrue);

    // Press the button padding rather than the text itself.
    final gesture = await tester.startGesture(
      tester.getTopLeft(button) + const Offset(4, 4),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(_titleParagraphs(_longTitle), findsNWidgets(2));
    final fullTitle = tester.renderObject<RenderParagraph>(
      _titleParagraphs(_longTitle).last,
    );
    expect(fullTitle.didExceedMaxLines, isFalse);
    expect(fullTitle.size.height, greaterThan(label.size.height));
    expect(find.byType(ComicDetailPage), findsOneWidget);
    expect(find.byType(ReaderPage), findsNothing);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_titleParagraphs(_longTitle), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(_titleParagraphs(_longTitle), findsOneWidget);
    expect(find.byType(ComicDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
