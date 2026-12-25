import 'package:drift/drift.dart';

@DataClassName('FollowingRecord')
class FollowingComics extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get metadata => text()();
  @override
  Set<Column> get primaryKey => {source, comicId};
}

@DataClassName('ImageFavoriteRecord')
class ImageFavorites extends Table {
  TextColumn get key => text()();
  TextColumn get metadata => text()();
  IntColumn get addedAt => integer()();
  @override
  Set<Column> get primaryKey => {key};
}

@DataClassName('ComicSnapshotRecord')
class ComicSnapshots extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get contentJson => text()();
  TextColumn get sequencesJson => text()();
  @override
  Set<Column> get primaryKey => {source, comicId};
}

@DataClassName('SourceDisplayRecord')
class SourceDisplays extends Table {
  TextColumn get source => text()();
  TextColumn get declarationJson => text()();
  @override
  Set<Column> get primaryKey => {source};
}

@DataClassName('DownloadTaskRecord')
class DownloadTasks extends Table {
  TextColumn get id => text()();
  TextColumn get metadata => text()();
  TextColumn get state => text()();
  IntColumn get pageCount => integer().withDefault(const Constant(0))();
  TextColumn get error => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('DownloadedChapterRecord')
class DownloadedChapters extends Table {
  TextColumn get id => text()();
  TextColumn get metadata => text()();
  IntColumn get pageCount => integer()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('FavoriteList')
class FavoriteLists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

@DataClassName('FavoriteComic')
class FavoriteComics extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get title => text()();
  TextColumn get metadata => text().nullable()();
  IntColumn get addedAt => integer()();

  @override
  Set<Column> get primaryKey => {source, comicId};
}

@DataClassName('FavoriteMembership')
class FavoriteMemberships extends Table {
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get listId => integer()();
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  IntColumn get addedAt => integer()();

  @override
  Set<Column> get primaryKey => {listId, source, comicId};
}

class FavoriteViews extends Table {
  TextColumn get key => text()();
  TextColumn get data => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DataClassName('FavoriteSetting')
class FavoriteSettings extends Table {
  IntColumn get id => integer()();
  IntColumn get lastVisitedListId => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('HistoryEntry')
class ReadingHistory extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get chapterId => text()();
  IntColumn get chapterNumber => integer()();
  BoolColumn get hasMultipleChapters => boolean()();
  TextColumn get title => text()();
  TextColumn get comicTitle => text().nullable()();
  TextColumn get summaryJson => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  IntColumn get pageCount => integer()();
  IntColumn get pageIndex => integer()();
  RealColumn get pageOffset => real()();
  BoolColumn get completed => boolean()();
  IntColumn get lastReadAtMicros => integer()();

  @override
  Set<Column> get primaryKey => {source, comicId};
}

/// Metadata belongs to local imports; image files live in the private directory.
class LocalComics extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  IntColumn get pageCount =>
      integer().customConstraint('NOT NULL CHECK (page_count > 0)')();
  DateTimeColumn get importedAt => dateTime()();
  TextColumn get chapters => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('ReadLaterEntry')
class ReadLaterComics extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get title => text()();
  TextColumn get summaryJson => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  IntColumn get addedAtMicros => integer()();

  @override
  Set<Column> get primaryKey => {source, comicId};
}

@DataClassName('SourceRecord')
class Sources extends Table {
  TextColumn get id => text()();
  TextColumn get manifestJson => text()();
  TextColumn get scriptName => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get repositoryUrl => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SourceRepositoryRecord')
class SourceRepositories extends Table {
  TextColumn get url => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get homepage => text().nullable()();
  IntColumn get addedAt => integer()();
  @override
  Set<Column> get primaryKey => {url};
}

@DataClassName('SourceSettingRecord')
class SourceSettings extends Table {
  TextColumn get sourceId => text()();
  TextColumn get key => text()();
  TextColumn get valueJson => text().nullable()();
  BoolColumn get secret => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {sourceId, key};
}

@DataClassName('SourceStateRecord')
class SourceState extends Table {
  TextColumn get sourceId => text()();
  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  @override
  Set<Column> get primaryKey => {sourceId, key};
}
