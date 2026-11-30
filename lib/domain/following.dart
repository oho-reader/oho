import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';

/// Chapter identities are source-local and remain known even after deletion.
class FollowingEntry {
  FollowingEntry({
    required this.comic,
    required this.addedAt,
    required Set<String> known,
    Set<String> opened = const {},
    List<ChapterInfo> unread = const [],
  }) : known = Set.unmodifiable(known),
       opened = Set.unmodifiable(opened),
       unread = List.unmodifiable(unread);

  final ComicSummary comic;
  final int addedAt;
  final Set<String> known;
  final Set<String> opened;
  final List<ChapterInfo> unread;
  bool get hasUpdates => unread.isNotEmpty;

  FollowingEntry observe(ComicSummary summary, List<ChapterInfo> chapters) {
    final pending = unread.map((chapter) => chapter.id).toSet();
    return FollowingEntry(
      comic: summary,
      addedAt: addedAt,
      known: {...known, ...chapters.map((chapter) => chapter.id)},
      opened: opened,
      unread: [
        for (final chapter in chapters)
          if (!opened.contains(chapter.id) &&
              (!known.contains(chapter.id) || pending.contains(chapter.id)))
            chapter,
      ],
    );
  }

  FollowingEntry open(String chapterId) => FollowingEntry(
    comic: comic,
    addedAt: addedAt,
    known: known,
    opened: {...opened, chapterId},
    unread: unread.where((chapter) => chapter.id != chapterId).toList(),
  );

  FollowingEntry withComic(ComicSummary next) => FollowingEntry(
    comic: next,
    addedAt: addedAt,
    known: known,
    opened: opened,
    unread: unread,
  );

  Map<String, Object?> toJson() => {
    'source': comic.sourceId,
    'comic': comic.toJson(),
    'addedAt': addedAt,
    'known': known.toList(),
    'opened': opened.toList(),
    'unread': unread.map((chapter) => chapter.toJson()).toList(),
  };

  factory FollowingEntry.fromJson(Map json) {
    Set<String> ids(String key) {
      final values = (json[key] as List).cast<String>();
      if (values.length > 100000 ||
          values.toSet().length != values.length ||
          values.any((id) => id.isEmpty || id.length > 4096)) {
        throw const FormatException('Invalid following chapter identities');
      }
      return values.toSet();
    }

    final source = json['source'] as String;
    final comic = ComicSummary.fromJson(source, json['comic'] as Map);
    final addedAt = json['addedAt'] as int;
    final known = ids('known');
    final opened = ids('opened');
    final raw = json['unread'] as List;
    if (source.isEmpty ||
        source.length > 1024 ||
        comic.id.isEmpty ||
        comic.id.length > 4096 ||
        comic.title.isEmpty ||
        addedAt < 0 ||
        raw.length > 100000) {
      throw const FormatException('Invalid following entry');
    }
    final unread = raw
        .map((value) => ChapterInfo.fromJson(value as Map))
        .toList();
    final pending = unread.map((chapter) => chapter.id).toSet();
    if (pending.length != unread.length ||
        !known.containsAll(pending) ||
        pending.any(opened.contains)) {
      throw const FormatException('Invalid following updates');
    }
    return FollowingEntry(
      comic: comic,
      addedAt: addedAt,
      known: known,
      opened: opened,
      unread: unread,
    );
  }
}
