// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LocalComicsTable extends LocalComics
    with TableInfo<$LocalComicsTable, LocalComic> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalComicsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageCountMeta = const VerificationMeta(
    'pageCount',
  );
  @override
  late final GeneratedColumn<int> pageCount = GeneratedColumn<int>(
    'page_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL CHECK (page_count > 0)',
  );
  static const VerificationMeta _importedAtMeta = const VerificationMeta(
    'importedAt',
  );
  @override
  late final GeneratedColumn<DateTime> importedAt = GeneratedColumn<DateTime>(
    'imported_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, title, pageCount, importedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_comics';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalComic> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    } else if (isInserting) {
      context.missing(_pageCountMeta);
    }
    if (data.containsKey('imported_at')) {
      context.handle(
        _importedAtMeta,
        importedAt.isAcceptableOrUnknown(data['imported_at']!, _importedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_importedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalComic map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalComic(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
      importedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}imported_at'],
      )!,
    );
  }

  @override
  $LocalComicsTable createAlias(String alias) {
    return $LocalComicsTable(attachedDatabase, alias);
  }
}

class LocalComic extends DataClass implements Insertable<LocalComic> {
  final String id;
  final String title;
  final int pageCount;
  final DateTime importedAt;
  const LocalComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['page_count'] = Variable<int>(pageCount);
    map['imported_at'] = Variable<DateTime>(importedAt);
    return map;
  }

  LocalComicsCompanion toCompanion(bool nullToAbsent) {
    return LocalComicsCompanion(
      id: Value(id),
      title: Value(title),
      pageCount: Value(pageCount),
      importedAt: Value(importedAt),
    );
  }

  factory LocalComic.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalComic(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
      importedAt: serializer.fromJson<DateTime>(json['importedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'pageCount': serializer.toJson<int>(pageCount),
      'importedAt': serializer.toJson<DateTime>(importedAt),
    };
  }

  LocalComic copyWith({
    String? id,
    String? title,
    int? pageCount,
    DateTime? importedAt,
  }) => LocalComic(
    id: id ?? this.id,
    title: title ?? this.title,
    pageCount: pageCount ?? this.pageCount,
    importedAt: importedAt ?? this.importedAt,
  );
  LocalComic copyWithCompanion(LocalComicsCompanion data) {
    return LocalComic(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      importedAt: data.importedAt.present
          ? data.importedAt.value
          : this.importedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalComic(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('pageCount: $pageCount, ')
          ..write('importedAt: $importedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, title, pageCount, importedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalComic &&
          other.id == this.id &&
          other.title == this.title &&
          other.pageCount == this.pageCount &&
          other.importedAt == this.importedAt);
}

class LocalComicsCompanion extends UpdateCompanion<LocalComic> {
  final Value<String> id;
  final Value<String> title;
  final Value<int> pageCount;
  final Value<DateTime> importedAt;
  final Value<int> rowid;
  const LocalComicsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.importedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalComicsCompanion.insert({
    required String id,
    required String title,
    required int pageCount,
    required DateTime importedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       pageCount = Value(pageCount),
       importedAt = Value(importedAt);
  static Insertable<LocalComic> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<int>? pageCount,
    Expression<DateTime>? importedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (pageCount != null) 'page_count': pageCount,
      if (importedAt != null) 'imported_at': importedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalComicsCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<int>? pageCount,
    Value<DateTime>? importedAt,
    Value<int>? rowid,
  }) {
    return LocalComicsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      pageCount: pageCount ?? this.pageCount,
      importedAt: importedAt ?? this.importedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (importedAt.present) {
      map['imported_at'] = Variable<DateTime>(importedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalComicsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('pageCount: $pageCount, ')
          ..write('importedAt: $importedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReadingHistoryTable extends ReadingHistory
    with TableInfo<$ReadingHistoryTable, HistoryEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadingHistoryTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<String> comicId = GeneratedColumn<String>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _chapterIdMeta = const VerificationMeta(
    'chapterId',
  );
  @override
  late final GeneratedColumn<String> chapterId = GeneratedColumn<String>(
    'chapter_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageCountMeta = const VerificationMeta(
    'pageCount',
  );
  @override
  late final GeneratedColumn<int> pageCount = GeneratedColumn<int>(
    'page_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageIndexMeta = const VerificationMeta(
    'pageIndex',
  );
  @override
  late final GeneratedColumn<int> pageIndex = GeneratedColumn<int>(
    'page_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageOffsetMeta = const VerificationMeta(
    'pageOffset',
  );
  @override
  late final GeneratedColumn<double> pageOffset = GeneratedColumn<double>(
    'page_offset',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _completedMeta = const VerificationMeta(
    'completed',
  );
  @override
  late final GeneratedColumn<bool> completed = GeneratedColumn<bool>(
    'completed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("completed" IN (0, 1))',
    ),
  );
  static const VerificationMeta _lastReadAtMicrosMeta = const VerificationMeta(
    'lastReadAtMicros',
  );
  @override
  late final GeneratedColumn<int> lastReadAtMicros = GeneratedColumn<int>(
    'last_read_at_micros',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    source,
    comicId,
    chapterId,
    title,
    pageCount,
    pageIndex,
    pageOffset,
    completed,
    lastReadAtMicros,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'reading_history';
  @override
  VerificationContext validateIntegrity(
    Insertable<HistoryEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceMeta);
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('chapter_id')) {
      context.handle(
        _chapterIdMeta,
        chapterId.isAcceptableOrUnknown(data['chapter_id']!, _chapterIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chapterIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    } else if (isInserting) {
      context.missing(_pageCountMeta);
    }
    if (data.containsKey('page_index')) {
      context.handle(
        _pageIndexMeta,
        pageIndex.isAcceptableOrUnknown(data['page_index']!, _pageIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_pageIndexMeta);
    }
    if (data.containsKey('page_offset')) {
      context.handle(
        _pageOffsetMeta,
        pageOffset.isAcceptableOrUnknown(data['page_offset']!, _pageOffsetMeta),
      );
    } else if (isInserting) {
      context.missing(_pageOffsetMeta);
    }
    if (data.containsKey('completed')) {
      context.handle(
        _completedMeta,
        completed.isAcceptableOrUnknown(data['completed']!, _completedMeta),
      );
    } else if (isInserting) {
      context.missing(_completedMeta);
    }
    if (data.containsKey('last_read_at_micros')) {
      context.handle(
        _lastReadAtMicrosMeta,
        lastReadAtMicros.isAcceptableOrUnknown(
          data['last_read_at_micros']!,
          _lastReadAtMicrosMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastReadAtMicrosMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {source, comicId};
  @override
  HistoryEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HistoryEntry(
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_id'],
      )!,
      chapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chapter_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
      pageIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_index'],
      )!,
      pageOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}page_offset'],
      )!,
      completed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}completed'],
      )!,
      lastReadAtMicros: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_read_at_micros'],
      )!,
    );
  }

  @override
  $ReadingHistoryTable createAlias(String alias) {
    return $ReadingHistoryTable(attachedDatabase, alias);
  }
}

class HistoryEntry extends DataClass implements Insertable<HistoryEntry> {
  final String source;
  final String comicId;
  final String chapterId;
  final String title;
  final int pageCount;
  final int pageIndex;
  final double pageOffset;
  final bool completed;
  final int lastReadAtMicros;
  const HistoryEntry({
    required this.source,
    required this.comicId,
    required this.chapterId,
    required this.title,
    required this.pageCount,
    required this.pageIndex,
    required this.pageOffset,
    required this.completed,
    required this.lastReadAtMicros,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['chapter_id'] = Variable<String>(chapterId);
    map['title'] = Variable<String>(title);
    map['page_count'] = Variable<int>(pageCount);
    map['page_index'] = Variable<int>(pageIndex);
    map['page_offset'] = Variable<double>(pageOffset);
    map['completed'] = Variable<bool>(completed);
    map['last_read_at_micros'] = Variable<int>(lastReadAtMicros);
    return map;
  }

  ReadingHistoryCompanion toCompanion(bool nullToAbsent) {
    return ReadingHistoryCompanion(
      source: Value(source),
      comicId: Value(comicId),
      chapterId: Value(chapterId),
      title: Value(title),
      pageCount: Value(pageCount),
      pageIndex: Value(pageIndex),
      pageOffset: Value(pageOffset),
      completed: Value(completed),
      lastReadAtMicros: Value(lastReadAtMicros),
    );
  }

  factory HistoryEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HistoryEntry(
      source: serializer.fromJson<String>(json['source']),
      comicId: serializer.fromJson<String>(json['comicId']),
      chapterId: serializer.fromJson<String>(json['chapterId']),
      title: serializer.fromJson<String>(json['title']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
      pageIndex: serializer.fromJson<int>(json['pageIndex']),
      pageOffset: serializer.fromJson<double>(json['pageOffset']),
      completed: serializer.fromJson<bool>(json['completed']),
      lastReadAtMicros: serializer.fromJson<int>(json['lastReadAtMicros']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'chapterId': serializer.toJson<String>(chapterId),
      'title': serializer.toJson<String>(title),
      'pageCount': serializer.toJson<int>(pageCount),
      'pageIndex': serializer.toJson<int>(pageIndex),
      'pageOffset': serializer.toJson<double>(pageOffset),
      'completed': serializer.toJson<bool>(completed),
      'lastReadAtMicros': serializer.toJson<int>(lastReadAtMicros),
    };
  }

  HistoryEntry copyWith({
    String? source,
    String? comicId,
    String? chapterId,
    String? title,
    int? pageCount,
    int? pageIndex,
    double? pageOffset,
    bool? completed,
    int? lastReadAtMicros,
  }) => HistoryEntry(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    chapterId: chapterId ?? this.chapterId,
    title: title ?? this.title,
    pageCount: pageCount ?? this.pageCount,
    pageIndex: pageIndex ?? this.pageIndex,
    pageOffset: pageOffset ?? this.pageOffset,
    completed: completed ?? this.completed,
    lastReadAtMicros: lastReadAtMicros ?? this.lastReadAtMicros,
  );
  HistoryEntry copyWithCompanion(ReadingHistoryCompanion data) {
    return HistoryEntry(
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      chapterId: data.chapterId.present ? data.chapterId.value : this.chapterId,
      title: data.title.present ? data.title.value : this.title,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      pageIndex: data.pageIndex.present ? data.pageIndex.value : this.pageIndex,
      pageOffset: data.pageOffset.present
          ? data.pageOffset.value
          : this.pageOffset,
      completed: data.completed.present ? data.completed.value : this.completed,
      lastReadAtMicros: data.lastReadAtMicros.present
          ? data.lastReadAtMicros.value
          : this.lastReadAtMicros,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HistoryEntry(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('title: $title, ')
          ..write('pageCount: $pageCount, ')
          ..write('pageIndex: $pageIndex, ')
          ..write('pageOffset: $pageOffset, ')
          ..write('completed: $completed, ')
          ..write('lastReadAtMicros: $lastReadAtMicros')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    source,
    comicId,
    chapterId,
    title,
    pageCount,
    pageIndex,
    pageOffset,
    completed,
    lastReadAtMicros,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HistoryEntry &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.chapterId == this.chapterId &&
          other.title == this.title &&
          other.pageCount == this.pageCount &&
          other.pageIndex == this.pageIndex &&
          other.pageOffset == this.pageOffset &&
          other.completed == this.completed &&
          other.lastReadAtMicros == this.lastReadAtMicros);
}

class ReadingHistoryCompanion extends UpdateCompanion<HistoryEntry> {
  final Value<String> source;
  final Value<String> comicId;
  final Value<String> chapterId;
  final Value<String> title;
  final Value<int> pageCount;
  final Value<int> pageIndex;
  final Value<double> pageOffset;
  final Value<bool> completed;
  final Value<int> lastReadAtMicros;
  final Value<int> rowid;
  const ReadingHistoryCompanion({
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.chapterId = const Value.absent(),
    this.title = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.pageIndex = const Value.absent(),
    this.pageOffset = const Value.absent(),
    this.completed = const Value.absent(),
    this.lastReadAtMicros = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadingHistoryCompanion.insert({
    required String source,
    required String comicId,
    required String chapterId,
    required String title,
    required int pageCount,
    required int pageIndex,
    required double pageOffset,
    required bool completed,
    required int lastReadAtMicros,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       comicId = Value(comicId),
       chapterId = Value(chapterId),
       title = Value(title),
       pageCount = Value(pageCount),
       pageIndex = Value(pageIndex),
       pageOffset = Value(pageOffset),
       completed = Value(completed),
       lastReadAtMicros = Value(lastReadAtMicros);
  static Insertable<HistoryEntry> custom({
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<String>? chapterId,
    Expression<String>? title,
    Expression<int>? pageCount,
    Expression<int>? pageIndex,
    Expression<double>? pageOffset,
    Expression<bool>? completed,
    Expression<int>? lastReadAtMicros,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (chapterId != null) 'chapter_id': chapterId,
      if (title != null) 'title': title,
      if (pageCount != null) 'page_count': pageCount,
      if (pageIndex != null) 'page_index': pageIndex,
      if (pageOffset != null) 'page_offset': pageOffset,
      if (completed != null) 'completed': completed,
      if (lastReadAtMicros != null) 'last_read_at_micros': lastReadAtMicros,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReadingHistoryCompanion copyWith({
    Value<String>? source,
    Value<String>? comicId,
    Value<String>? chapterId,
    Value<String>? title,
    Value<int>? pageCount,
    Value<int>? pageIndex,
    Value<double>? pageOffset,
    Value<bool>? completed,
    Value<int>? lastReadAtMicros,
    Value<int>? rowid,
  }) {
    return ReadingHistoryCompanion(
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      chapterId: chapterId ?? this.chapterId,
      title: title ?? this.title,
      pageCount: pageCount ?? this.pageCount,
      pageIndex: pageIndex ?? this.pageIndex,
      pageOffset: pageOffset ?? this.pageOffset,
      completed: completed ?? this.completed,
      lastReadAtMicros: lastReadAtMicros ?? this.lastReadAtMicros,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<String>(comicId.value);
    }
    if (chapterId.present) {
      map['chapter_id'] = Variable<String>(chapterId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (pageIndex.present) {
      map['page_index'] = Variable<int>(pageIndex.value);
    }
    if (pageOffset.present) {
      map['page_offset'] = Variable<double>(pageOffset.value);
    }
    if (completed.present) {
      map['completed'] = Variable<bool>(completed.value);
    }
    if (lastReadAtMicros.present) {
      map['last_read_at_micros'] = Variable<int>(lastReadAtMicros.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadingHistoryCompanion(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('title: $title, ')
          ..write('pageCount: $pageCount, ')
          ..write('pageIndex: $pageIndex, ')
          ..write('pageOffset: $pageOffset, ')
          ..write('completed: $completed, ')
          ..write('lastReadAtMicros: $lastReadAtMicros, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  late final $LocalComicsTable localComics = $LocalComicsTable(this);
  late final $ReadingHistoryTable readingHistory = $ReadingHistoryTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localComics,
    readingHistory,
  ];
}
