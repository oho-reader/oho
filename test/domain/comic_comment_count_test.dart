import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

void main() {
  const previous = ComicSummary(
    sourceId: 'site',
    id: 'comic',
    title: 'Comic',
    commentCount: 12,
  );

  for (final count in [null, 0, 42]) {
    test('comment count $count survives serialized snapshots', () {
      final data = {
        'id': 'comic',
        'title': 'Comic',
        'commentCount': count,
        'chapters': <Object?>[],
        'fields': <String, Object?>{},
      };
      validateSourceResult('getComic', data, display: SourceDisplay.empty);
      final comic = ComicSummary.fromJson('site', data);
      final restored = ComicSummary.fromJson(
        'site',
        jsonDecode(jsonEncode(comic.toJson())) as Map,
      );
      expect(restored.commentCount, count);
    });
  }

  test('detail omission preserves count and null clears it', () {
    final preserved = ComicDetails.merge(previous, {'id': 'comic'});
    expect(preserved.summary.commentCount, 12);
    final updated = ComicDetails.merge(previous, {
      'id': 'comic',
      'commentCount': 0,
    });
    expect(updated.summary.commentCount, 0);
    expect(
      ComicDetails.merge(previous, {
        'id': 'comic',
      }, previousDetails: updated).summary.commentCount,
      0,
    );
    expect(
      ComicDetails.merge(previous, {
        'id': 'comic',
        'commentCount': null,
      }).summary.commentCount,
      isNull,
    );
  });

  for (final count in [-1, 1.5, '12', true]) {
    test('invalid comment count $count is rejected at both boundaries', () {
      final data = {'id': 'comic', 'title': 'Comic', 'commentCount': count};
      expect(
        () => ComicSummary.fromJson('site', data),
        throwsA(isA<SourceException>()),
      );
      expect(
        () => validateSourceResult('getComic', {
          ...data,
          'fields': <String, Object?>{},
        }, display: SourceDisplay.empty),
        throwsA(isA<SourceException>()),
      );
    });
  }
}
