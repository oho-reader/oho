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

class $FavoriteListsTable extends FavoriteLists
    with TableInfo<$FavoriteListsTable, FavoriteList> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteListsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  @override
  List<GeneratedColumn> get $columns => [id, name];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_lists';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteList> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FavoriteList map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteList(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
    );
  }

  @override
  $FavoriteListsTable createAlias(String alias) {
    return $FavoriteListsTable(attachedDatabase, alias);
  }
}

class FavoriteList extends DataClass implements Insertable<FavoriteList> {
  final int id;
  final String name;
  const FavoriteList({required this.id, required this.name});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    return map;
  }

  FavoriteListsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteListsCompanion(id: Value(id), name: Value(name));
  }

  factory FavoriteList.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteList(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
    };
  }

  FavoriteList copyWith({int? id, String? name}) =>
      FavoriteList(id: id ?? this.id, name: name ?? this.name);
  FavoriteList copyWithCompanion(FavoriteListsCompanion data) {
    return FavoriteList(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteList(')
          ..write('id: $id, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteList && other.id == this.id && other.name == this.name);
}

class FavoriteListsCompanion extends UpdateCompanion<FavoriteList> {
  final Value<int> id;
  final Value<String> name;
  const FavoriteListsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
  });
  FavoriteListsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
  }) : name = Value(name);
  static Insertable<FavoriteList> custom({
    Expression<int>? id,
    Expression<String>? name,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
    });
  }

  FavoriteListsCompanion copyWith({Value<int>? id, Value<String>? name}) {
    return FavoriteListsCompanion(id: id ?? this.id, name: name ?? this.name);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteListsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }
}

class $FavoriteComicsTable extends FavoriteComics
    with TableInfo<$FavoriteComicsTable, FavoriteComic> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteComicsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<int> addedAt = GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [source, comicId, title, addedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_comics';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteComic> instance, {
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
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {source, comicId};
  @override
  FavoriteComic map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteComic(
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $FavoriteComicsTable createAlias(String alias) {
    return $FavoriteComicsTable(attachedDatabase, alias);
  }
}

class FavoriteComic extends DataClass implements Insertable<FavoriteComic> {
  final String source;
  final String comicId;
  final String title;
  final int addedAt;
  const FavoriteComic({
    required this.source,
    required this.comicId,
    required this.title,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['title'] = Variable<String>(title);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  FavoriteComicsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteComicsCompanion(
      source: Value(source),
      comicId: Value(comicId),
      title: Value(title),
      addedAt: Value(addedAt),
    );
  }

  factory FavoriteComic.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteComic(
      source: serializer.fromJson<String>(json['source']),
      comicId: serializer.fromJson<String>(json['comicId']),
      title: serializer.fromJson<String>(json['title']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'title': serializer.toJson<String>(title),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  FavoriteComic copyWith({
    String? source,
    String? comicId,
    String? title,
    int? addedAt,
  }) => FavoriteComic(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    title: title ?? this.title,
    addedAt: addedAt ?? this.addedAt,
  );
  FavoriteComic copyWithCompanion(FavoriteComicsCompanion data) {
    return FavoriteComic(
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      title: data.title.present ? data.title.value : this.title,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteComic(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(source, comicId, title, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteComic &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.title == this.title &&
          other.addedAt == this.addedAt);
}

class FavoriteComicsCompanion extends UpdateCompanion<FavoriteComic> {
  final Value<String> source;
  final Value<String> comicId;
  final Value<String> title;
  final Value<int> addedAt;
  final Value<int> rowid;
  const FavoriteComicsCompanion({
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.title = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteComicsCompanion.insert({
    required String source,
    required String comicId,
    required String title,
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       comicId = Value(comicId),
       title = Value(title),
       addedAt = Value(addedAt);
  static Insertable<FavoriteComic> custom({
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<String>? title,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (title != null) 'title': title,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteComicsCompanion copyWith({
    Value<String>? source,
    Value<String>? comicId,
    Value<String>? title,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return FavoriteComicsCompanion(
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      title: title ?? this.title,
      addedAt: addedAt ?? this.addedAt,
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
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<int>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteComicsCompanion(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoriteMembershipsTable extends FavoriteMemberships
    with TableInfo<$FavoriteMembershipsTable, FavoriteMembership> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteMembershipsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _listIdMeta = const VerificationMeta('listId');
  @override
  late final GeneratedColumn<int> listId = GeneratedColumn<int>(
    'list_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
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
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<int> addedAt = GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [listId, source, comicId, addedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_memberships';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteMembership> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('list_id')) {
      context.handle(
        _listIdMeta,
        listId.isAcceptableOrUnknown(data['list_id']!, _listIdMeta),
      );
    } else if (isInserting) {
      context.missing(_listIdMeta);
    }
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
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {listId, source, comicId};
  @override
  FavoriteMembership map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteMembership(
      listId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}list_id'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_id'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $FavoriteMembershipsTable createAlias(String alias) {
    return $FavoriteMembershipsTable(attachedDatabase, alias);
  }
}

class FavoriteMembership extends DataClass
    implements Insertable<FavoriteMembership> {
  final int listId;
  final String source;
  final String comicId;
  final int addedAt;
  const FavoriteMembership({
    required this.listId,
    required this.source,
    required this.comicId,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['list_id'] = Variable<int>(listId);
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  FavoriteMembershipsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteMembershipsCompanion(
      listId: Value(listId),
      source: Value(source),
      comicId: Value(comicId),
      addedAt: Value(addedAt),
    );
  }

  factory FavoriteMembership.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteMembership(
      listId: serializer.fromJson<int>(json['listId']),
      source: serializer.fromJson<String>(json['source']),
      comicId: serializer.fromJson<String>(json['comicId']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'listId': serializer.toJson<int>(listId),
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  FavoriteMembership copyWith({
    int? listId,
    String? source,
    String? comicId,
    int? addedAt,
  }) => FavoriteMembership(
    listId: listId ?? this.listId,
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    addedAt: addedAt ?? this.addedAt,
  );
  FavoriteMembership copyWithCompanion(FavoriteMembershipsCompanion data) {
    return FavoriteMembership(
      listId: data.listId.present ? data.listId.value : this.listId,
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteMembership(')
          ..write('listId: $listId, ')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(listId, source, comicId, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteMembership &&
          other.listId == this.listId &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.addedAt == this.addedAt);
}

class FavoriteMembershipsCompanion extends UpdateCompanion<FavoriteMembership> {
  final Value<int> listId;
  final Value<String> source;
  final Value<String> comicId;
  final Value<int> addedAt;
  final Value<int> rowid;
  const FavoriteMembershipsCompanion({
    this.listId = const Value.absent(),
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteMembershipsCompanion.insert({
    required int listId,
    required String source,
    required String comicId,
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : listId = Value(listId),
       source = Value(source),
       comicId = Value(comicId),
       addedAt = Value(addedAt);
  static Insertable<FavoriteMembership> custom({
    Expression<int>? listId,
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (listId != null) 'list_id': listId,
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteMembershipsCompanion copyWith({
    Value<int>? listId,
    Value<String>? source,
    Value<String>? comicId,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return FavoriteMembershipsCompanion(
      listId: listId ?? this.listId,
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (listId.present) {
      map['list_id'] = Variable<int>(listId.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<String>(comicId.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<int>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteMembershipsCompanion(')
          ..write('listId: $listId, ')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoriteSettingsTable extends FavoriteSettings
    with TableInfo<$FavoriteSettingsTable, FavoriteSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _defaultListIdMeta = const VerificationMeta(
    'defaultListId',
  );
  @override
  late final GeneratedColumn<int> defaultListId = GeneratedColumn<int>(
    'default_list_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, defaultListId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteSetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('default_list_id')) {
      context.handle(
        _defaultListIdMeta,
        defaultListId.isAcceptableOrUnknown(
          data['default_list_id']!,
          _defaultListIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FavoriteSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteSetting(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      defaultListId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}default_list_id'],
      ),
    );
  }

  @override
  $FavoriteSettingsTable createAlias(String alias) {
    return $FavoriteSettingsTable(attachedDatabase, alias);
  }
}

class FavoriteSetting extends DataClass implements Insertable<FavoriteSetting> {
  final int id;
  final int? defaultListId;
  const FavoriteSetting({required this.id, this.defaultListId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || defaultListId != null) {
      map['default_list_id'] = Variable<int>(defaultListId);
    }
    return map;
  }

  FavoriteSettingsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteSettingsCompanion(
      id: Value(id),
      defaultListId: defaultListId == null && nullToAbsent
          ? const Value.absent()
          : Value(defaultListId),
    );
  }

  factory FavoriteSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteSetting(
      id: serializer.fromJson<int>(json['id']),
      defaultListId: serializer.fromJson<int?>(json['defaultListId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'defaultListId': serializer.toJson<int?>(defaultListId),
    };
  }

  FavoriteSetting copyWith({
    int? id,
    Value<int?> defaultListId = const Value.absent(),
  }) => FavoriteSetting(
    id: id ?? this.id,
    defaultListId: defaultListId.present
        ? defaultListId.value
        : this.defaultListId,
  );
  FavoriteSetting copyWithCompanion(FavoriteSettingsCompanion data) {
    return FavoriteSetting(
      id: data.id.present ? data.id.value : this.id,
      defaultListId: data.defaultListId.present
          ? data.defaultListId.value
          : this.defaultListId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteSetting(')
          ..write('id: $id, ')
          ..write('defaultListId: $defaultListId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, defaultListId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteSetting &&
          other.id == this.id &&
          other.defaultListId == this.defaultListId);
}

class FavoriteSettingsCompanion extends UpdateCompanion<FavoriteSetting> {
  final Value<int> id;
  final Value<int?> defaultListId;
  const FavoriteSettingsCompanion({
    this.id = const Value.absent(),
    this.defaultListId = const Value.absent(),
  });
  FavoriteSettingsCompanion.insert({
    this.id = const Value.absent(),
    this.defaultListId = const Value.absent(),
  });
  static Insertable<FavoriteSetting> custom({
    Expression<int>? id,
    Expression<int>? defaultListId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (defaultListId != null) 'default_list_id': defaultListId,
    });
  }

  FavoriteSettingsCompanion copyWith({
    Value<int>? id,
    Value<int?>? defaultListId,
  }) {
    return FavoriteSettingsCompanion(
      id: id ?? this.id,
      defaultListId: defaultListId ?? this.defaultListId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (defaultListId.present) {
      map['default_list_id'] = Variable<int>(defaultListId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteSettingsCompanion(')
          ..write('id: $id, ')
          ..write('defaultListId: $defaultListId')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  late final $LocalComicsTable localComics = $LocalComicsTable(this);
  late final $ReadingHistoryTable readingHistory = $ReadingHistoryTable(this);
  late final $FavoriteListsTable favoriteLists = $FavoriteListsTable(this);
  late final $FavoriteComicsTable favoriteComics = $FavoriteComicsTable(this);
  late final $FavoriteMembershipsTable favoriteMemberships =
      $FavoriteMembershipsTable(this);
  late final $FavoriteSettingsTable favoriteSettings = $FavoriteSettingsTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localComics,
    readingHistory,
    favoriteLists,
    favoriteComics,
    favoriteMemberships,
    favoriteSettings,
  ];
}
