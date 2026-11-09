import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/tags/dictionary.dart';

class _SlowReleaseTransport implements TranslationTransport {
  @override
  Future<Stream<List<int>>> open(Uri uri, CancelToken cancel) async {
    return (() async* {
      yield utf8.encode('{');
      await Future<void>.delayed(const Duration(seconds: 9));
      yield utf8.encode(
        '"tag_name":"current","published_at":"2026-01-01T00:00:00Z"}',
      );
    })();
  }

  @override
  void close() {}
}

void main() {
  test('accepts a release response with a nine-second data gap', () async {
    final downloader = TranslationDownloader(_SlowReleaseTransport());
    addTearDown(downloader.close);

    expect(
      await downloader.download(CancelToken(), currentRelease: 'current'),
      isNull,
    );
  });
}
