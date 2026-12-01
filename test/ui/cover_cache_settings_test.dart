import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/settings/settings_page.dart';

final _pngBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aB1cAAAAASUVORK5CYII=',
  ),
);

void _noop() {}

SettingsPage _settingsPage() => const SettingsPage(
  onOpenAppearanceSettings: _noop,
  onOpenBrowsingSettings: _noop,
  onOpenReaderSettings: _noop,
  onOpenDownloadSettings: _noop,
  onOpenSources: _noop,
  onOpenBackup: _noop,
  onOpenSecurityDiagnostics: _noop,
  onOpenAbout: _noop,
);

class _CountingComicRepository extends ComicRepository {
  _CountingComicRepository(this.cache, this.fetchBytes) : super(covers: cache);

  final CoverCache cache;
  final Future<Uint8List> Function(ComicSummary summary) fetchBytes;

  @override
  Future<Uint8List?> cover(ComicSummary summary) =>
      cache.getOrFetch(summary, () => fetchBytes(summary));
}

void main() {
  testWidgets(
    'SettingsPage shows cover cache size and clears immediately with SnackBar',
    (tester) async {
      final cache = CoverCache();
      addTearDown(cache.close);

      final comic = const ComicSummary(
        sourceId: 'site',
        id: '1',
        title: 'Comic 1',
        coverUrl: 'https://example.invalid/cover.png',
      );
      await cache.getOrFetch(comic, () async => Uint8List(2048));
      expect(cache.totalBytes, 2048);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coverCacheProvider.overrideWithValue(cache)],
          child: MaterialApp(home: _settingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('清除封面缓存'), findsOneWidget);
      expect(find.text('已缓存 2.0 KB'), findsOneWidget);

      await tester.tap(find.text('清除封面缓存'));
      await tester.pumpAndSettle();

      // No confirmation dialog should appear; cache is cleared directly.
      expect(find.byType(AlertDialog), findsNothing);
      expect(cache.totalBytes, 0);
      expect(find.text('暂无缓存'), findsOneWidget);
      expect(find.text('已清除封面缓存（释放 2.0 KB）'), findsOneWidget);
    },
  );

  testWidgets('SettingsPage allows clearing even when disk cache is empty', (
    tester,
  ) async {
    final cache = CoverCache();
    addTearDown(cache.close);

    final comic = const ComicSummary(
      sourceId: 'site',
      id: 'empty',
      title: 'Empty',
      coverUrl: 'https://example.invalid/empty.png',
    );
    final beforeEpoch = cache.epoch(comic.identity);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [coverCacheProvider.overrideWithValue(cache)],
        child: MaterialApp(home: _settingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('暂无缓存'), findsOneWidget);
    await tester.tap(find.text('清除封面缓存'));
    await tester.pumpAndSettle();

    expect(cache.epoch(comic.identity), greaterThan(beforeEpoch));
    expect(find.text('已清除封面缓存'), findsOneWidget);
  });

  testWidgets(
    'clearing cover cache forces mounted ComicThumbnail to re-fetch cover',
    (tester) async {
      final cache = CoverCache();
      addTearDown(cache.close);

      var fetches = 0;
      final repository = _CountingComicRepository(cache, (_) async {
        fetches++;
        return _pngBytes;
      });
      const comic = ComicSummary(
        sourceId: 'site',
        id: '42',
        title: 'Mounted Comic',
        coverUrl: 'https://example.invalid/42.png',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coverCacheProvider.overrideWithValue(cache)],
          child: MaterialApp(
            home: Column(
              children: [
                ComicThumbnail(content: repository, summary: comic),
                Expanded(child: _settingsPage()),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(fetches, 1);

      await tester.tap(find.text('清除封面缓存'));
      await tester.pumpAndSettle();

      expect(fetches, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
