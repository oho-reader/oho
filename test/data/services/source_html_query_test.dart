import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/runtime/html_query.dart';
import 'package:oho/domain/source.dart';

void main() {
  test('select and query accept empty or whitespace HTML strings', () {
    final cache = SourceHtmlCache();

    expect(
      cache.select({'html': '', 'selector': 'div.pic_box > a > img'}),
      isEmpty,
    );
    expect(
      cache.select({'html': '   \n\t  ', 'selector': 'div.userwrap > h2'}),
      isEmpty,
    );
    expect(
      cache.query({
        'html': '',
        'queries': ['div.userwrap > h2', '#sr_pub'],
      }),
      [isEmpty, isEmpty],
    );
  });

  test('select and query reject non-string html and empty selectors', () {
    final cache = SourceHtmlCache();

    expect(
      () => cache.select({'html': null, 'selector': 'a'}),
      throwsA(
        isA<SourceException>()
            .having((e) => e.code, 'code', 'invalidData')
            .having((e) => e.message, 'message', 'html must be a string'),
      ),
    );
    expect(
      () => cache.query({
        'html': 123,
        'queries': ['a'],
      }),
      throwsA(
        isA<SourceException>()
            .having((e) => e.code, 'code', 'invalidData')
            .having((e) => e.message, 'message', 'html must be a string'),
      ),
    );
    expect(
      () => cache.select({'html': '', 'selector': '   '}),
      throwsA(
        isA<SourceException>()
            .having((e) => e.code, 'code', 'invalidData')
            .having(
              (e) => e.message,
              'message',
              'selector must be a non-empty string',
            ),
      ),
    );
  });
}
