import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

void main() {
  const summary = ComicSummary(sourceId: 'site', id: '1', title: 'Comic');

  test('detail subtitle merges, clears and survives like changes without entering summaries', () {
    final details = ComicDetails.merge(summary, {
      'id': '1',
      'detailSubtitle': 'Alternate title',
    });
    expect(details.detailSubtitle, 'Alternate title');
    expect(details.summary.toJson().containsKey('detailSubtitle'), isFalse);
    expect(
      details.withLike(const ComicLike(isLiked: true)).detailSubtitle,
      'Alternate title',
    );
    expect(
      ComicDetails.merge(summary, {
        'id': '1',
      }, previousDetails: details).detailSubtitle,
      'Alternate title',
    );
    expect(
      ComicDetails.merge(summary, {
        'id': '1',
        'detailSubtitle': null,
      }, previousDetails: details).detailSubtitle,
      isNull,
    );
  });

  test('source contract accepts null or nonblank detail subtitles and rejects malformed values', () {
    for (final subtitle in [null, 'Alternate title', '', '  ', 42, true, []]) {
      void validate() => validateSourceResult('getComic', {
        'id': '1',
        'title': 'Comic',
        'fields': <String, Object?>{},
        'chapters': <Object?>[],
        'detailSubtitle': subtitle,
      }, display: SourceDisplay.empty);
      if (subtitle == null || subtitle == 'Alternate title') {
        expect(validate, returnsNormally);
      } else {
        expect(validate, throwsA(isA<SourceException>()));
      }
    }
  });
}
