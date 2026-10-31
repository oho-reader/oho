import 'package:drift/drift.dart';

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
