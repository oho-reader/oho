import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

void main() {
  const summary = ComicSummary(sourceId: 'site', id: '1', title: 'Comic');

  test(
    'fresh details own like state, not persisted summaries or old accounts',
    () {
      final liked = ComicDetails.merge(summary, {
        'id': '1',
        'likesCount': 0,
        'isLiked': true,
        'canUnlike': false,
      });
      expect(liked.likesCount, 0);
      expect(liked.isLiked, isTrue);
      expect(liked.canUnlike, isFalse);
      expect(liked.summary.toJson().containsKey('isLiked'), isFalse);
      expect(liked.summary.toJson().containsKey('likesCount'), isFalse);
      final fresh = ComicDetails.merge(summary, {
        'id': '1',
      }, previousDetails: liked);
      expect(fresh.isLiked, isFalse);
      expect(fresh.likesCount, isNull);
      expect(fresh.canUnlike, isTrue);
    },
  );

  test(
    'like result requires boolean state and accepts unknown/zero counts',
    () {
      for (final count in [null, 0, 42]) {
        validateSourceResult('setLike', {'isLiked': true, 'likesCount': count});
        validateSourceResult('getComic', {
          'id': '1',
          'title': 'Comic',
          'fields': <String, Object?>{},
          'isLiked': false,
          'likesCount': count,
          'chapters': <Object?>[],
        }, display: SourceDisplay.empty);
      }
      for (final state in [null, 1, 'true']) {
        expect(
          () => validateSourceResult('setLike', {'isLiked': state}),
          throwsA(isA<SourceException>()),
        );
      }
    },
  );

  for (final count in [-1, 1.5, '12', true]) {
    test('invalid like count $count fails at the source boundary', () {
      expect(
        () => validateSourceResult('setLike', {
          'isLiked': true,
          'likesCount': count,
        }),
        throwsA(isA<SourceException>()),
      );
      expect(
        () => ComicDetails.merge(summary, {'id': '1', 'likesCount': count}),
        throwsA(isA<SourceException>()),
      );
    });
  }

  test('malformed detail state and one-way capability are rejected', () {
    for (final key in ['isLiked', 'canUnlike']) {
      expect(
        () => ComicDetails.merge(summary, {'id': '1', key: 'true'}),
        throwsA(isA<SourceException>()),
      );
    }
  });
}
