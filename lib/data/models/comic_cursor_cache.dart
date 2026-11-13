import 'package:oho/domain/pagination.dart';

/// Shared query storage, independent of one view's current navigation sequence.
class ComicCursorCache {
  bool refreshHead = false;
  final requests = <String, ComicPage>{};
  final positions = <String, ComicPage>{};
}
