import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/tags/dictionary.dart';

final _index = TranslationIndex(
  {'release': 'new'},
  {
    'female': {'test': 'translated'},
  },
);

class _Preferences implements PreferencesStore {
  @override
  Future<void> setString(String key, String value) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Cache extends TranslationCache {
  _Cache() : super(Directory('unused'));
  TranslationIndex? committed;

  @override
  Future<void> commit(TranslationIndex index) async => committed = index;
}

class _Downloader extends TranslationDownloader {
  _Downloader({this.delay = const Duration(seconds: 40)})
    : super(GithubTranslationTransport());
  final Duration delay;
  CancelToken? cancel;

  @override
  Future<TranslationIndex?> download(
    CancelToken cancel, {
    String? currentRelease,
  }) async {
    this.cancel = cancel;
    await Future<void>.delayed(delay);
    if (cancel.isCancelled) throw cancel.cancelError!;
    return _index;
  }
}

void main() {
  testWidgets('publishes an update that takes forty seconds', (tester) async {
    final cache = _Cache();
    final repository = TagTranslationRepository(
      preferences: _Preferences(),
      cache: cache,
      downloader: _Downloader(),
    );
    final update = repository.update();
    await tester.pump();
    await tester.pump(const Duration(seconds: 40));
    await update;

    expect(repository.error, isNull);
    expect(repository.index?.lookup('female', 'test'), 'translated');
    expect(cache.committed, repository.index);
    expect(repository.busy, isFalse);
    await repository.close();
  });

  testWidgets('still cancels a stalled update at the overall deadline', (
    tester,
  ) async {
    final downloader = _Downloader(delay: const Duration(minutes: 4));
    final repository = TagTranslationRepository(
      preferences: _Preferences(),
      cache: _Cache(),
      downloader: downloader,
    );
    final update = repository.update();
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    expect(downloader.cancel!.isCancelled, isTrue);
    await tester.pump(const Duration(minutes: 1));
    await update;
    expect(repository.index, isNull);
    expect(repository.error, isNotNull);
    await repository.close();
  });
}
