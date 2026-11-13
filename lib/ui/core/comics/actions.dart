import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_display.dart';

typedef OpenComicItem = Future<void> Function(
  BuildContext context,
  WidgetRef ref,
  ComicSummary comic,
  ComicDisplayEntry item,
);
final openComicItemProvider = Provider<OpenComicItem>(
  (ref) => throw StateError('Comic item navigation has not been supplied'),
);
