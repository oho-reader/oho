import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/tag_translation/tag_translation.dart';
import 'package:oho/services/tag_translation/tag_translation.dart';

import '../support/tag_translation.dart';

const tag = ComicTag(
  kind: 'language',
  name: 'english',
  group: 'Original group',
  searchQuery: 'language:english\$',
  translation: TagTranslationIdentity(namespace: 'language', name: 'english'),
);

class BrokenCache extends TranslationCache {
  BrokenCache(super.directory);
  @override
  Future<void> commit(TranslationIndex index) async =>
      throw FileSystemException('disk full');
}

void main() {
  late Directory directory;
  late TranslationPreferences preferences;
  late TranslationFakeTransport transport;
  late TagTranslationModel model;
  var now = DateTime.utc(2026, 10, 30);
  var wifi = true;
  TagTranslationModel create({
    TranslationCache? cache,
    Future<bool> Function()? connectivity,
  }) => TagTranslationModel(
    preferences: preferences,
    cache: cache ?? TranslationCache(directory),
    downloader: TranslationDownloader(transport),
    clock: () => now,
    isWifi: connectivity ?? () async => wifi,
  );
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho-translation-');
    preferences = TranslationPreferences();
    transport = TranslationFakeTransport();
    now = DateTime.utc(2026, 10, 30);
    wifi = true;
    model = create();
    await model.restore();
  });
  tearDown(() async {
    await model.close();
    await directory.delete(recursive: true);
  });

  test(
    'text fixture, exact identity, rows, query and snapshot unchanged',
    () async {
      final snapshot = tag.toJson();
      await model.update();
      expect(model.error, isNull);
      expect(model.label(tag, tagSystem: 'ehtag'), '英语');
      expect(
        model.label(
          const ComicTag(
            kind: 'language',
            name: 'english',
            translation: TagTranslationIdentity(
              namespace: 'artist',
              name: 'english',
            ),
          ),
          tagSystem: 'ehtag',
        ),
        '同名作者',
      );
      expect(
        model.label(
          const ComicTag(
            kind: 'language',
            name: 'english',
            translation: TagTranslationIdentity(
              namespace: 'Language',
              name: 'english',
            ),
          ),
          tagSystem: 'ehtag',
        ),
        'english',
      );
      expect(model.label(tag, tagSystem: null), 'english');
      expect(model.label(tag, tagSystem: 'other'), 'english');
      expect(
        model.label(
          const ComicTag(kind: 'language', name: 'english'),
          tagSystem: 'ehtag',
        ),
        'english',
      );
      expect(
        model.groupLabel('Original group', [tag], tagSystem: 'ehtag'),
        '语言',
      );
      expect(
        model.groupLabel('Original group', [tag], tagSystem: null),
        'Original group',
      );
      expect(tag.toJson(), snapshot);
      expect(tag.searchQuery, 'language:english\$');
      await model.setEnabled(false);
      expect(model.label(tag, tagSystem: 'ehtag'), 'english');
      expect(
        model.groupLabel('Original group', [tag], tagSystem: 'ehtag'),
        'Original group',
      );
      final calls = transport.calls;
      await model.checkForUpdates();
      await model.update();
      expect(transport.calls, calls);
    },
  );

  test('no library and unknown names fall back', () async {
    expect(model.label(tag, tagSystem: 'ehtag'), 'english');
    await model.update();
    expect(
      model.label(
        const ComicTag(
          kind: 'x',
          name: 'raw',
          translation: TagTranslationIdentity(
            namespace: 'language',
            name: 'missing',
          ),
        ),
        tagSystem: 'ehtag',
      ),
      'raw',
    );
  });

  test(
    'update failures retain old index and restart restores bound metadata',
    () async {
      await model.update();
      final old = model.index;
      transport.release = 'v7.fixture.2';
      transport.fail = true;
      await model.update();
      expect(model.index, same(old));
      expect(model.error, contains('已有翻译'));
      await model.close();
      transport = TranslationFakeTransport();
      model = create();
      await model.restore();
      expect(model.index?.metadata['release'], 'v7.fixture.1');
      expect(model.label(tag, tagSystem: 'ehtag'), '英语');
    },
  );

  for (final failure in [
    'schema',
    'digest',
    'advertised size',
    'stream size',
    'untrusted url',
  ]) {
    test('reject $failure without replacing valid cache', () async {
      await model.update();
      final old = model.index;
      transport.release = 'v7.fixture.2';
      switch (failure) {
        case 'schema':
          transport.fixture = translationFixture(version: 8);
        case 'digest':
          transport.digestOverride = 'sha256:${'0' * 64}';
        case 'advertised size':
          transport.sizeOverride = TranslationDownloader.maxDownloadBytes + 1;
        case 'stream size':
          transport.oversizedStream = true;
        case 'untrusted url':
          transport.assetUrl = 'https://example.org/db.text.json';
      }
      await model.update();
      expect(model.error, isNotNull);
      expect(model.index, same(old));
      expect(
        (await TranslationCache(directory).restore())?.metadata['release'],
        'v7.fixture.1',
      );
    });
  }

  test(
    'singleflight shares task; unchanged release avoids asset download',
    () async {
      transport.gate = Completer<void>();
      final first = model.update();
      await transport.entered.future;
      expect(model.update(), same(first));
      expect(model.checkForUpdates(), same(first));
      transport.gate!.complete();
      await first;
      expect(transport.calls, 2);
      await model.update();
      expect(transport.calls, 3);
    },
  );

  test(
    'weekly Wi-Fi, failure throttle, manual retry and persistent attempt',
    () async {
      wifi = false;
      await model.checkForUpdates();
      expect(transport.calls, 0);
      wifi = true;
      await model.checkForUpdates();
      expect(transport.calls, 0);
      await model.update();
      expect(transport.calls, 2);
      now = now.add(const Duration(days: 7));
      transport.fail = true;
      await model.checkForUpdates();
      expect(transport.calls, 3);
      await model.checkForUpdates();
      expect(transport.calls, 3);
      await model.close();
      transport = TranslationFakeTransport();
      model = create();
      await model.restore();
      await model.ensureInitialized();
      expect(transport.calls, 0);
    },
  );

  test(
    'first download permits non-Wi-Fi; enabled preference persists',
    () async {
      wifi = false;
      await model.ensureInitialized();
      expect(model.index, isNotNull);
      await model.setEnabled(false);
      await model.close();
      transport = TranslationFakeTransport();
      model = create();
      await model.restore();
      await model.ensureInitialized();
      expect(model.enabled, isFalse);
      expect(transport.calls, 0);
    },
  );

  test(
    'no Wi-Fi does not consume weekly HTTP attempt; later resume can retry',
    () async {
      wifi = false;
      await model.checkForUpdates();
      expect(transport.calls, 0);
      now = now.add(TagTranslationModel.wifiProbeInterval);
      wifi = true;
      await model.checkForUpdates();
      expect(transport.calls, 2);
      await model.checkForUpdates();
      expect(transport.calls, 2);
    },
  );

  test(
    'reentrant listener shares singleflight before initial notification',
    () async {
      Future<void>? reentrant;
      model.addListener(() {
        if (model.busy) reentrant ??= model.update();
      });
      final task = model.update();
      expect(reentrant, same(task));
      await task;
      expect(transport.calls, 2);
    },
  );

  test('connectivity failure is caught and throttled', () async {
    await model.close();
    model = create(
      connectivity: () async => throw StateError('plugin missing'),
    );
    await model.checkForUpdates();
    expect(model.error, contains('plugin missing'));
    await model.checkForUpdates();
    expect(transport.calls, 0);
  });

  test(
    'close cancels and drains in-flight download without late notify or write',
    () async {
      transport.gate = Completer<void>();
      var notifications = 0;
      model.addListener(() => notifications++);
      final task = model.update();
      await transport.entered.future;
      final count = notifications;
      await model.close();
      await task;
      expect(transport.closed, isTrue);
      expect(notifications, count);
      expect(model.index, isNull);
      expect(await TranslationCache(directory).restore(), isNull);
    },
  );

  test('disable cancels active download, later enable can retry', () async {
    transport.gate = Completer<void>();
    final task = model.update();
    await transport.entered.future;
    await model.setEnabled(false);
    await task;
    expect(model.index, isNull);
    transport.gate = null;
    await model.setEnabled(true);
    await model.update();
    expect(model.label(tag, tagSystem: 'ehtag'), '英语');
  });

  test(
    'disk write failure cannot replace current or persisted snapshot',
    () async {
      await model.update();
      await model.close();
      transport = TranslationFakeTransport()..release = 'v7.fixture.2';
      model = create(cache: BrokenCache(directory));
      await model.restore();
      await model.update();
      expect(model.index?.metadata['release'], 'v7.fixture.1');
      expect(model.error, contains('disk full'));
      expect(
        (await TranslationCache(directory).restore())?.metadata['release'],
        'v7.fixture.1',
      );
    },
  );

  test('corrupt newest cache falls back to previous snapshot', () async {
    await model.update();
    transport.release = 'v7.fixture.2';
    await model.update();
    final files = await directory
        .list()
        .where((f) => f.path.endsWith('.index'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    await files.first.writeAsString('{broken');
    expect(
      (await TranslationCache(directory).restore())?.metadata['release'],
      'v7.fixture.1',
    );
    await files.last.writeAsString('{}');
    expect(await TranslationCache(directory).restore(), isNull);
  });
}
