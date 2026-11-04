import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';

typedef OpenComicTag = Future<void> Function(
  BuildContext context,
  WidgetRef ref,
  ComicSummary comic,
  ComicTag tag,
);
final openComicTagProvider = Provider<OpenComicTag>(
  (ref) => throw StateError('Tag navigation has not been supplied'),
);
