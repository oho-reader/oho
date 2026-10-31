import 'package:flutter_test/flutter_test.dart';
import 'package:oho/utils/http_cookies.dart';

void main() {
  // Login cookies can contain Base64 padding; truncating '=' invalidates tokens.
  test(
    'Cookie values preserve padding, embedded equals and duplicate names',
    () {
      expect(
        parseCookieHeader('session=YWJj==;token=a=b=c; empty=;session=second'),
        [
          (name: 'session', value: 'YWJj=='),
          (name: 'token', value: 'a=b=c'),
          (name: 'empty', value: ''),
          (name: 'session', value: 'second'),
        ],
      );
      expect(parseCookieHeader(null), isEmpty);
      expect(parseCookieHeader(''), isEmpty);
      expect(parseCookieHeader(' ; '), isEmpty);
    },
  );

  test('Malformed headers fail without echoing credential data', () {
    expect(
      () => parseCookieHeader('sensitive-token-without-separator'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.toString(),
          'message',
          isNot(contains('sensitive-token')),
        ),
      ),
    );
  });
}
