import 'dart:async';

import 'package:flutter/material.dart';

import '../models/comics.dart';
import '../models/history.dart';
import '../models/reader.dart';
import '../ui/reader/reader_page.dart';
import '../ui/reader/reader_settings_page.dart';

void openReaderSettings(BuildContext context) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const ReaderSettingsPage()));
}

/// Owns route lifetime; session preparation and persistence belong to the module.
class ReadingNavigation {
  const ReadingNavigation({this.history});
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
