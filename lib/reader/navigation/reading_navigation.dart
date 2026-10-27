import 'dart:async';

import 'package:flutter/material.dart';

import '../../content/reading_chapter.dart';
import '../../content/reading_position.dart';
import '../../library/history/store.dart';
import '../../preferences/reader/preferences.dart';
import '../progress.dart';
import '../reader_page.dart';

/// Every comic entry point goes through the same history lookup and reading
/// session. An explicit chapter overrides resume; ordinary opens resume history.
class ReadingNavigation {
  const ReadingNavigation({required this.preferences, this.history});

  final ReaderPreferences preferences;
  final HistoryStore? history;

  Future<void> open(
    BuildContext context, {
    required ComicIdentity comic,
    required FutureOr<ReadingChapter> Function(String chapterId) loadChapter,
    required String firstChapterId,
    String? explicitChapterId,
  }) async {
    final previous = await history?.find(comic);
    final chapterId =
        explicitChapterId ?? previous?.chapterId ?? firstChapterId;
    final chapter = await loadChapter(chapterId);
    if (!context.mounted) return;
    final position =
        explicitChapterId == null && previous?.chapterId == chapterId
        ? previous!.position
        : const ReadingPosition();
    final progress = ReadingProgress(
      save: (position) async {
        await history?.save(
          comic: comic,
          chapterId: chapterId,
          title: chapter.title,
          pageCount: chapter.pageCount,
          position: position,
        );
      },
      onError: (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法保存阅读进度：$error')));
        }
      },
    );

    final route = MaterialPageRoute<void>(
      builder: (_) => ReaderPage(
        chapter: chapter,
        preferences: preferences,
        initialPosition: position,
        progress: progress,
      ),
    );
    await Navigator.of(context).push<void>(route);
    await route.completed;
    // Route disposal flushes its last debounced position after the exit animation.
    // Wait for disposal as well as writes before exposing the list again.
    await progress.flush();
  }
}
