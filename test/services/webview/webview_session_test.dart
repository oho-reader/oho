import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/webview/webview_session.dart';

void main() {
  // A platform return-value difference must not corrupt extracted credentials.
  // These checks use plain Dart values, no WebView or source JS engine.
  test('Android JSON strings and WebKit strings normalize identically', () {
    const token = 'escaped\\token"with==padding';
    final result = jsonEncode({
      'value': {'token': token},
    });
    final android = TemporaryWebViewSession.normalizeJavaScriptResult(
      jsonEncode(result),
      encodedStrings: true,
    );
    final webkit = TemporaryWebViewSession.normalizeJavaScriptResult(
      result,
      encodedStrings: false,
    );
    expect(android, result);
    expect(webkit, result);
    expect((jsonDecode(android! as String) as Map)['value'], {'token': token});
    expect(
      TemporaryWebViewSession.normalizeJavaScriptResult(
        jsonEncode('Browser/1.0'),
        encodedStrings: true,
      ),
      'Browser/1.0',
    );
  });
}
