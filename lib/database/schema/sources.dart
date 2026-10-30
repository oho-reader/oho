import 'package:drift/drift.dart';

@DataClassName('SourceRecord')
class Sources extends Table {
  TextColumn get id => text()();
  TextColumn get manifestJson => text()();
  TextColumn get scriptName => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {id};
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
