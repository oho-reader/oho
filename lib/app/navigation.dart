import 'dart:async';

import 'package:flutter/material.dart';

import '../content/comic_identity.dart';
import '../content/reading_chapter.dart';
import '../library/history.dart';
import '../preferences/reader.dart';
import '../reader/session.dart';
import '../ui/pages/reader/reader.dart';
import '../ui/pages/settings/reader.dart';

void openReaderSettings(BuildContext context, ReaderPreferences preferences) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ReaderSettingsPage(preferences: preferences),
    ),
  );
}

/// Owns route lifetime; session preparation and persistence belong to the module.
class ReadingNavigation {
  const ReadingNavigation({required this.preferences, this.history});
  final ReaderPreferences preferences;
  final History? history;

  Future<void> open(
    BuildContext context, {
    required ComicIdentity comic,
    required FutureOr<ReadingChapter> Function(String chapterId) loadChapter,
    required String firstChapterId,
    String? explicitChapterId,
  }) async {
    final session = await ReadingSession.prepare(
      comic: comic,
      loadChapter: loadChapter,
      firstChapterId: firstChapterId,
      explicitChapterId: explicitChapterId,
      history: history,
      onSaveError: (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法保存阅读进度：$error')));
        }
      },
    );
    if (!context.mounted) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => ReaderPage(
        chapter: session.chapter,
        preferences: preferences,
        initialPosition: session.position,
        progress: session.progress,
      ),
    );
    await Navigator.of(context).push<void>(route);
    await route.completed;
    // Disposal flushes the last debounced position after the exit animation.
    await session.progress.flush();
  }
}
