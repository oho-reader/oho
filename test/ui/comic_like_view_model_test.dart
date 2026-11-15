import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';

const _summary = ComicSummary(
  sourceId: 'site',
  id: '1',
  title: 'Comic',
  readingMode: 'gallery',
);

class _Comics extends ComicRepository {
  bool supported = true;
  ComicDetails fresh = ComicDetails(_summary, likesCount: 12);
  final calls = <bool>[];
  Future<ComicLike> Function(bool)? write;

  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory((_) async => {'items': [], 'nextCursor': null});
  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async => fresh;
  @override
  Future<bool> supportsComments(ComicIdentity comic) async => false;
  @override
  Future<bool> supportsLikes(ComicIdentity comic) async => supported;
  @override
  Future<ComicLike> setLike(ComicIdentity comic, bool isLiked) {
    calls.add(isLiked);
    return write?.call(isLiked) ?? Future.value(ComicLike(isLiked: isLiked));
  }
}

void main() {
  late _Comics comics;
  late ComicDetailViewModel model;
  setUp(() {
    comics = _Comics();
    model = ComicDetailViewModel(comics, _summary, null, null);
  });
  tearDown(() => model.dispose());

  test('capability comes from the source, not count availability', () async {
    comics.fresh = ComicDetails(_summary);
    await model.loadDetails();
    expect(model.canLike, isTrue);
    expect(model.details.isLiked, isFalse);
    comics.supported = false;
    await model.loadDetails();
    expect(model.canLike, isFalse);
    await model.toggleLike();
    expect(comics.calls, isEmpty);
  });

  test(
    'waits for confirmation and ignores repeated taps and refreshes',
    () async {
      await model.loadDetails();
      final pending = Completer<ComicLike>();
      comics.write = (_) => pending.future;
      final operation = model.toggleLike();
      expect(model.liking, isTrue);
      expect(model.details.isLiked, isFalse);
      expect(model.details.likesCount, 12);
      await model.toggleLike();
      await model.refresh();
      expect(comics.calls, [true]);
      pending.complete(const ComicLike(isLiked: true, likesCount: 20));
      await operation;
      expect(model.liking, isFalse);
      expect(model.details.isLiked, isTrue);
      expect(model.details.likesCount, 20);
    },
  );

  test(
    'missing returned count uses state delta, including unlike and zero',
    () async {
      await model.loadDetails();
      await model.toggleLike();
      expect(model.details.likesCount, 13);
      await model.toggleLike();
      expect(model.details.likesCount, 12);
      model.details = ComicDetails(_summary, likesCount: 0, isLiked: true);
      await model.toggleLike();
      expect(model.details.likesCount, 0);
      model.details = ComicDetails(_summary);
      await model.toggleLike();
      expect(model.details.likesCount, isNull);
    },
  );

  test(
    'returned state wins over requested state without a fake count increment',
    () async {
      await model.loadDetails();
      comics.write = (_) async => const ComicLike(isLiked: false);
      await model.toggleLike();
      expect(model.details.isLiked, isFalse);
      expect(model.details.likesCount, 12);
    },
  );

  test(
    'failure preserves state, releases button, and does not retry',
    () async {
      await model.loadDetails();
      comics.write = (_) async =>
          throw const SourceException('loginRequired', 'Login');
      await expectLater(model.toggleLike(), throwsA(isA<SourceException>()));
      expect(model.details.isLiked, isFalse);
      expect(model.details.likesCount, 12);
      expect(model.liking, isFalse);
      expect(comics.calls, [true]);
    },
  );

  test('fresh details reset old account state to false', () async {
    model.details = ComicDetails(_summary, isLiked: true);
    comics.fresh = ComicDetails(_summary);
    await model.loadDetails();
    expect(model.details.isLiked, isFalse);
  });

  test('one-way source disables further writes after success', () async {
    comics.fresh = ComicDetails(_summary, canUnlike: false);
    await model.loadDetails();
    await model.toggleLike();
    await model.toggleLike();
    expect(model.details.isLiked, isTrue);
    expect(comics.calls, [true]);
  });

  test('disposed view model ignores late results', () async {
    final other = ComicDetailViewModel(comics, _summary, null, null);
    await other.loadDetails();
    final pending = Completer<ComicLike>();
    comics.write = (_) => pending.future;
    final operation = other.toggleLike();
    other.dispose();
    pending.complete(const ComicLike(isLiked: true));
    await operation;
    expect(other.details.isLiked, isFalse);
  });
}
