// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $FollowingComicsTable extends FollowingComics
    with TableInfo<$FollowingComicsTable, FollowingRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FollowingComicsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _metadataMeta = const VerificationMeta(
    'metadata',
  );
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
    'metadata',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [source, comicId, metadata];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'following_comics';
  @override
  VerificationContext validateIntegrity(
    Insertable<FollowingRecord> instance, {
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
    if (data.containsKey('metadata')) {
      context.handle(
        _metadataMeta,
        metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta),
      );
    } else if (isInserting) {
      context.missing(_metadataMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {source, comicId};
  @override
  FollowingRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FollowingRecord(
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_id'],
      )!,
      metadata: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata'],
      )!,
    );
  }

  @override
  $FollowingComicsTable createAlias(String alias) {
    return $FollowingComicsTable(attachedDatabase, alias);
  }
}

class FollowingRecord extends DataClass implements Insertable<FollowingRecord> {
  final String source;
  final String comicId;
  final String metadata;
  const FollowingRecord({
    required this.source,
    required this.comicId,
    required this.metadata,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['metadata'] = Variable<String>(metadata);
    return map;
  }

  FollowingComicsCompanion toCompanion(bool nullToAbsent) {
    return FollowingComicsCompanion(
      source: Value(source),
      comicId: Value(comicId),
      metadata: Value(metadata),
    );
  }

  factory FollowingRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FollowingRecord(
      source: serializer.fromJson<String>(json['source']),
      comicId: serializer.fromJson<String>(json['comicId']),
      metadata: serializer.fromJson<String>(json['metadata']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'metadata': serializer.toJson<String>(metadata),
    };
  }

  FollowingRecord copyWith({
    String? source,
    String? comicId,
    String? metadata,
  }) => FollowingRecord(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    metadata: metadata ?? this.metadata,
  );
  FollowingRecord copyWithCompanion(FollowingComicsCompanion data) {
    return FollowingRecord(
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FollowingRecord(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('metadata: $metadata')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(source, comicId, metadata);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FollowingRecord &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.metadata == this.metadata);
}

class FollowingComicsCompanion extends UpdateCompanion<FollowingRecord> {
  final Value<String> source;
  final Value<String> comicId;
  final Value<String> metadata;
  final Value<int> rowid;
  const FollowingComicsCompanion({
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.metadata = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FollowingComicsCompanion.insert({
    required String source,
    required String comicId,
    required String metadata,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       comicId = Value(comicId),
       metadata = Value(metadata);
  static Insertable<FollowingRecord> custom({
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<String>? metadata,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (metadata != null) 'metadata': metadata,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FollowingComicsCompanion copyWith({
    Value<String>? source,
    Value<String>? comicId,
    Value<String>? metadata,
    Value<int>? rowid,
  }) {
    return FollowingComicsCompanion(
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      metadata: metadata ?? this.metadata,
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
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FollowingComicsCompanion(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('metadata: $metadata, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ImageFavoritesTable extends ImageFavorites
    with TableInfo<$ImageFavoritesTable, ImageFavoriteRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ImageFavoritesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _metadataMeta = const VerificationMeta(
    'metadata',
  );
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
    'metadata',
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
  List<GeneratedColumn> get $columns => [key, metadata, addedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'image_favorites';
  @override
  VerificationContext validateIntegrity(
    Insertable<ImageFavoriteRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('metadata')) {
      context.handle(
        _metadataMeta,
        metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta),
      );
    } else if (isInserting) {
      context.missing(_metadataMeta);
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
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  ImageFavoriteRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ImageFavoriteRecord(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      metadata: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $ImageFavoritesTable createAlias(String alias) {
    return $ImageFavoritesTable(attachedDatabase, alias);
  }
}

class ImageFavoriteRecord extends DataClass
    implements Insertable<ImageFavoriteRecord> {
  final String key;
  final String metadata;
  final int addedAt;
  const ImageFavoriteRecord({
    required this.key,
    required this.metadata,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['metadata'] = Variable<String>(metadata);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  ImageFavoritesCompanion toCompanion(bool nullToAbsent) {
    return ImageFavoritesCompanion(
      key: Value(key),
      metadata: Value(metadata),
      addedAt: Value(addedAt),
    );
  }

  factory ImageFavoriteRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ImageFavoriteRecord(
      key: serializer.fromJson<String>(json['key']),
      metadata: serializer.fromJson<String>(json['metadata']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'metadata': serializer.toJson<String>(metadata),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  ImageFavoriteRecord copyWith({String? key, String? metadata, int? addedAt}) =>
      ImageFavoriteRecord(
        key: key ?? this.key,
        metadata: metadata ?? this.metadata,
        addedAt: addedAt ?? this.addedAt,
      );
  ImageFavoriteRecord copyWithCompanion(ImageFavoritesCompanion data) {
    return ImageFavoriteRecord(
      key: data.key.present ? data.key.value : this.key,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ImageFavoriteRecord(')
          ..write('key: $key, ')
          ..write('metadata: $metadata, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, metadata, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ImageFavoriteRecord &&
          other.key == this.key &&
          other.metadata == this.metadata &&
          other.addedAt == this.addedAt);
}

class ImageFavoritesCompanion extends UpdateCompanion<ImageFavoriteRecord> {
  final Value<String> key;
  final Value<String> metadata;
  final Value<int> addedAt;
  final Value<int> rowid;
  const ImageFavoritesCompanion({
    this.key = const Value.absent(),
    this.metadata = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ImageFavoritesCompanion.insert({
    required String key,
    required String metadata,
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       metadata = Value(metadata),
       addedAt = Value(addedAt);
  static Insertable<ImageFavoriteRecord> custom({
    Expression<String>? key,
    Expression<String>? metadata,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (metadata != null) 'metadata': metadata,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ImageFavoritesCompanion copyWith({
    Value<String>? key,
    Value<String>? metadata,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return ImageFavoritesCompanion(
      key: key ?? this.key,
      metadata: metadata ?? this.metadata,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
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
    return (StringBuffer('ImageFavoritesCompanion(')
          ..write('key: $key, ')
          ..write('metadata: $metadata, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ComicSnapshotsTable extends ComicSnapshots
    with TableInfo<$ComicSnapshotsTable, ComicSnapshotRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ComicSnapshotsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _contentJsonMeta = const VerificationMeta(
    'contentJson',
  );
  @override
  late final GeneratedColumn<String> contentJson = GeneratedColumn<String>(
    'content_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sequencesJsonMeta = const VerificationMeta(
    'sequencesJson',
  );
  @override
  late final GeneratedColumn<String> sequencesJson = GeneratedColumn<String>(
    'sequences_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    source,
    comicId,
    contentJson,
    sequencesJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'comic_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<ComicSnapshotRecord> instance, {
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
    if (data.containsKey('content_json')) {
      context.handle(
        _contentJsonMeta,
        contentJson.isAcceptableOrUnknown(
          data['content_json']!,
          _contentJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_contentJsonMeta);
    }
    if (data.containsKey('sequences_json')) {
      context.handle(
        _sequencesJsonMeta,
        sequencesJson.isAcceptableOrUnknown(
          data['sequences_json']!,
          _sequencesJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sequencesJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {source, comicId};
  @override
  ComicSnapshotRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ComicSnapshotRecord(
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_id'],
      )!,
      contentJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_json'],
      )!,
      sequencesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sequences_json'],
      )!,
    );
  }

  @override
  $ComicSnapshotsTable createAlias(String alias) {
    return $ComicSnapshotsTable(attachedDatabase, alias);
  }
}

class ComicSnapshotRecord extends DataClass
    implements Insertable<ComicSnapshotRecord> {
  final String source;
  final String comicId;
  final String contentJson;
  final String sequencesJson;
  const ComicSnapshotRecord({
    required this.source,
    required this.comicId,
    required this.contentJson,
    required this.sequencesJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['content_json'] = Variable<String>(contentJson);
    map['sequences_json'] = Variable<String>(sequencesJson);
    return map;
  }

  ComicSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return ComicSnapshotsCompanion(
      source: Value(source),
      comicId: Value(comicId),
      contentJson: Value(contentJson),
      sequencesJson: Value(sequencesJson),
    );
  }

  factory ComicSnapshotRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ComicSnapshotRecord(
      source: serializer.fromJson<String>(json['source']),
      comicId: serializer.fromJson<String>(json['comicId']),
      contentJson: serializer.fromJson<String>(json['contentJson']),
      sequencesJson: serializer.fromJson<String>(json['sequencesJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'contentJson': serializer.toJson<String>(contentJson),
      'sequencesJson': serializer.toJson<String>(sequencesJson),
    };
  }

  ComicSnapshotRecord copyWith({
    String? source,
    String? comicId,
    String? contentJson,
    String? sequencesJson,
  }) => ComicSnapshotRecord(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    contentJson: contentJson ?? this.contentJson,
    sequencesJson: sequencesJson ?? this.sequencesJson,
  );
  ComicSnapshotRecord copyWithCompanion(ComicSnapshotsCompanion data) {
    return ComicSnapshotRecord(
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      contentJson: data.contentJson.present
          ? data.contentJson.value
          : this.contentJson,
      sequencesJson: data.sequencesJson.present
          ? data.sequencesJson.value
          : this.sequencesJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ComicSnapshotRecord(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('contentJson: $contentJson, ')
          ..write('sequencesJson: $sequencesJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(source, comicId, contentJson, sequencesJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicSnapshotRecord &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.contentJson == this.contentJson &&
          other.sequencesJson == this.sequencesJson);
}

class ComicSnapshotsCompanion extends UpdateCompanion<ComicSnapshotRecord> {
  final Value<String> source;
  final Value<String> comicId;
  final Value<String> contentJson;
  final Value<String> sequencesJson;
  final Value<int> rowid;
  const ComicSnapshotsCompanion({
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.contentJson = const Value.absent(),
    this.sequencesJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ComicSnapshotsCompanion.insert({
    required String source,
    required String comicId,
    required String contentJson,
    required String sequencesJson,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       comicId = Value(comicId),
       contentJson = Value(contentJson),
       sequencesJson = Value(sequencesJson);
  static Insertable<ComicSnapshotRecord> custom({
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<String>? contentJson,
    Expression<String>? sequencesJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (contentJson != null) 'content_json': contentJson,
      if (sequencesJson != null) 'sequences_json': sequencesJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ComicSnapshotsCompanion copyWith({
    Value<String>? source,
    Value<String>? comicId,
    Value<String>? contentJson,
    Value<String>? sequencesJson,
    Value<int>? rowid,
  }) {
    return ComicSnapshotsCompanion(
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      contentJson: contentJson ?? this.contentJson,
      sequencesJson: sequencesJson ?? this.sequencesJson,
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
    if (contentJson.present) {
      map['content_json'] = Variable<String>(contentJson.value);
    }
    if (sequencesJson.present) {
      map['sequences_json'] = Variable<String>(sequencesJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ComicSnapshotsCompanion(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('contentJson: $contentJson, ')
          ..write('sequencesJson: $sequencesJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SourceDisplaysTable extends SourceDisplays
    with TableInfo<$SourceDisplaysTable, SourceDisplayRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SourceDisplaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _declarationJsonMeta = const VerificationMeta(
    'declarationJson',
  );
  @override
  late final GeneratedColumn<String> declarationJson = GeneratedColumn<String>(
    'declaration_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [source, declarationJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'source_displays';
  @override
  VerificationContext validateIntegrity(
    Insertable<SourceDisplayRecord> instance, {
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
    if (data.containsKey('declaration_json')) {
      context.handle(
        _declarationJsonMeta,
        declarationJson.isAcceptableOrUnknown(
          data['declaration_json']!,
          _declarationJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_declarationJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {source};
  @override
  SourceDisplayRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SourceDisplayRecord(
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      declarationJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}declaration_json'],
      )!,
    );
  }

  @override
  $SourceDisplaysTable createAlias(String alias) {
    return $SourceDisplaysTable(attachedDatabase, alias);
  }
}

class SourceDisplayRecord extends DataClass
    implements Insertable<SourceDisplayRecord> {
  final String source;
  final String declarationJson;
  const SourceDisplayRecord({
    required this.source,
    required this.declarationJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['declaration_json'] = Variable<String>(declarationJson);
    return map;
  }

  SourceDisplaysCompanion toCompanion(bool nullToAbsent) {
    return SourceDisplaysCompanion(
      source: Value(source),
      declarationJson: Value(declarationJson),
    );
  }

  factory SourceDisplayRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SourceDisplayRecord(
      source: serializer.fromJson<String>(json['source']),
      declarationJson: serializer.fromJson<String>(json['declarationJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'source': serializer.toJson<String>(source),
      'declarationJson': serializer.toJson<String>(declarationJson),
    };
  }

  SourceDisplayRecord copyWith({String? source, String? declarationJson}) =>
      SourceDisplayRecord(
        source: source ?? this.source,
        declarationJson: declarationJson ?? this.declarationJson,
      );
  SourceDisplayRecord copyWithCompanion(SourceDisplaysCompanion data) {
    return SourceDisplayRecord(
      source: data.source.present ? data.source.value : this.source,
      declarationJson: data.declarationJson.present
          ? data.declarationJson.value
          : this.declarationJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SourceDisplayRecord(')
          ..write('source: $source, ')
          ..write('declarationJson: $declarationJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(source, declarationJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SourceDisplayRecord &&
          other.source == this.source &&
          other.declarationJson == this.declarationJson);
}

class SourceDisplaysCompanion extends UpdateCompanion<SourceDisplayRecord> {
  final Value<String> source;
  final Value<String> declarationJson;
  final Value<int> rowid;
  const SourceDisplaysCompanion({
    this.source = const Value.absent(),
    this.declarationJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SourceDisplaysCompanion.insert({
    required String source,
    required String declarationJson,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       declarationJson = Value(declarationJson);
  static Insertable<SourceDisplayRecord> custom({
    Expression<String>? source,
    Expression<String>? declarationJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (declarationJson != null) 'declaration_json': declarationJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SourceDisplaysCompanion copyWith({
    Value<String>? source,
    Value<String>? declarationJson,
    Value<int>? rowid,
  }) {
    return SourceDisplaysCompanion(
      source: source ?? this.source,
      declarationJson: declarationJson ?? this.declarationJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (declarationJson.present) {
      map['declaration_json'] = Variable<String>(declarationJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SourceDisplaysCompanion(')
          ..write('source: $source, ')
          ..write('declarationJson: $declarationJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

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
  static const VerificationMeta _chaptersMeta = const VerificationMeta(
    'chapters',
  );
  @override
  late final GeneratedColumn<String> chapters = GeneratedColumn<String>(
    'chapters',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    pageCount,
    importedAt,
    chapters,
  ];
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
    if (data.containsKey('chapters')) {
      context.handle(
        _chaptersMeta,
        chapters.isAcceptableOrUnknown(data['chapters']!, _chaptersMeta),
      );
    } else if (isInserting) {
      context.missing(_chaptersMeta);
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
      chapters: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chapters'],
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
  final String chapters;
  const LocalComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
    required this.chapters,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['page_count'] = Variable<int>(pageCount);
    map['imported_at'] = Variable<DateTime>(importedAt);
    map['chapters'] = Variable<String>(chapters);
    return map;
  }

  LocalComicsCompanion toCompanion(bool nullToAbsent) {
    return LocalComicsCompanion(
      id: Value(id),
      title: Value(title),
      pageCount: Value(pageCount),
      importedAt: Value(importedAt),
      chapters: Value(chapters),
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
      chapters: serializer.fromJson<String>(json['chapters']),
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
      'chapters': serializer.toJson<String>(chapters),
    };
  }

  LocalComic copyWith({
    String? id,
    String? title,
    int? pageCount,
    DateTime? importedAt,
    String? chapters,
  }) => LocalComic(
    id: id ?? this.id,
    title: title ?? this.title,
    pageCount: pageCount ?? this.pageCount,
    importedAt: importedAt ?? this.importedAt,
    chapters: chapters ?? this.chapters,
  );
  LocalComic copyWithCompanion(LocalComicsCompanion data) {
    return LocalComic(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      importedAt: data.importedAt.present
          ? data.importedAt.value
          : this.importedAt,
      chapters: data.chapters.present ? data.chapters.value : this.chapters,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalComic(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('pageCount: $pageCount, ')
          ..write('importedAt: $importedAt, ')
          ..write('chapters: $chapters')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, title, pageCount, importedAt, chapters);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalComic &&
          other.id == this.id &&
          other.title == this.title &&
          other.pageCount == this.pageCount &&
          other.importedAt == this.importedAt &&
          other.chapters == this.chapters);
}

class LocalComicsCompanion extends UpdateCompanion<LocalComic> {
  final Value<String> id;
  final Value<String> title;
  final Value<int> pageCount;
  final Value<DateTime> importedAt;
  final Value<String> chapters;
  final Value<int> rowid;
  const LocalComicsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.importedAt = const Value.absent(),
    this.chapters = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalComicsCompanion.insert({
    required String id,
    required String title,
    required int pageCount,
    required DateTime importedAt,
    required String chapters,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       pageCount = Value(pageCount),
       importedAt = Value(importedAt),
       chapters = Value(chapters);
  static Insertable<LocalComic> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<int>? pageCount,
    Expression<DateTime>? importedAt,
    Expression<String>? chapters,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (pageCount != null) 'page_count': pageCount,
      if (importedAt != null) 'imported_at': importedAt,
      if (chapters != null) 'chapters': chapters,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalComicsCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<int>? pageCount,
    Value<DateTime>? importedAt,
    Value<String>? chapters,
    Value<int>? rowid,
  }) {
    return LocalComicsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      pageCount: pageCount ?? this.pageCount,
      importedAt: importedAt ?? this.importedAt,
      chapters: chapters ?? this.chapters,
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
    if (chapters.present) {
      map['chapters'] = Variable<String>(chapters.value);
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
          ..write('chapters: $chapters, ')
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
  static const VerificationMeta _chapterNumberMeta = const VerificationMeta(
    'chapterNumber',
  );
  @override
  late final GeneratedColumn<int> chapterNumber = GeneratedColumn<int>(
    'chapter_number',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hasMultipleChaptersMeta =
      const VerificationMeta('hasMultipleChapters');
  @override
  late final GeneratedColumn<bool> hasMultipleChapters = GeneratedColumn<bool>(
    'has_multiple_chapters',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_multiple_chapters" IN (0, 1))',
    ),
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
  static const VerificationMeta _comicTitleMeta = const VerificationMeta(
    'comicTitle',
  );
  @override
  late final GeneratedColumn<String> comicTitle = GeneratedColumn<String>(
    'comic_title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _summaryJsonMeta = const VerificationMeta(
    'summaryJson',
  );
  @override
  late final GeneratedColumn<String> summaryJson = GeneratedColumn<String>(
    'summary_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
    chapterNumber,
    hasMultipleChapters,
    title,
    comicTitle,
    summaryJson,
    coverUrl,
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
    if (data.containsKey('chapter_number')) {
      context.handle(
        _chapterNumberMeta,
        chapterNumber.isAcceptableOrUnknown(
          data['chapter_number']!,
          _chapterNumberMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_chapterNumberMeta);
    }
    if (data.containsKey('has_multiple_chapters')) {
      context.handle(
        _hasMultipleChaptersMeta,
        hasMultipleChapters.isAcceptableOrUnknown(
          data['has_multiple_chapters']!,
          _hasMultipleChaptersMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hasMultipleChaptersMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('comic_title')) {
      context.handle(
        _comicTitleMeta,
        comicTitle.isAcceptableOrUnknown(data['comic_title']!, _comicTitleMeta),
      );
    }
    if (data.containsKey('summary_json')) {
      context.handle(
        _summaryJsonMeta,
        summaryJson.isAcceptableOrUnknown(
          data['summary_json']!,
          _summaryJsonMeta,
        ),
      );
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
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
      chapterNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_number'],
      )!,
      hasMultipleChapters: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_multiple_chapters'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      comicTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_title'],
      ),
      summaryJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}summary_json'],
      ),
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      ),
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
  final int chapterNumber;
  final bool hasMultipleChapters;
  final String title;
  final String? comicTitle;
  final String? summaryJson;
  final String? coverUrl;
  final int pageCount;
  final int pageIndex;
  final double pageOffset;
  final bool completed;
  final int lastReadAtMicros;
  const HistoryEntry({
    required this.source,
    required this.comicId,
    required this.chapterId,
    required this.chapterNumber,
    required this.hasMultipleChapters,
    required this.title,
    this.comicTitle,
    this.summaryJson,
    this.coverUrl,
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
    map['chapter_number'] = Variable<int>(chapterNumber);
    map['has_multiple_chapters'] = Variable<bool>(hasMultipleChapters);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || comicTitle != null) {
      map['comic_title'] = Variable<String>(comicTitle);
    }
    if (!nullToAbsent || summaryJson != null) {
      map['summary_json'] = Variable<String>(summaryJson);
    }
    if (!nullToAbsent || coverUrl != null) {
      map['cover_url'] = Variable<String>(coverUrl);
    }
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
      chapterNumber: Value(chapterNumber),
      hasMultipleChapters: Value(hasMultipleChapters),
      title: Value(title),
      comicTitle: comicTitle == null && nullToAbsent
          ? const Value.absent()
          : Value(comicTitle),
      summaryJson: summaryJson == null && nullToAbsent
          ? const Value.absent()
          : Value(summaryJson),
      coverUrl: coverUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverUrl),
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
      chapterNumber: serializer.fromJson<int>(json['chapterNumber']),
      hasMultipleChapters: serializer.fromJson<bool>(
        json['hasMultipleChapters'],
      ),
      title: serializer.fromJson<String>(json['title']),
      comicTitle: serializer.fromJson<String?>(json['comicTitle']),
      summaryJson: serializer.fromJson<String?>(json['summaryJson']),
      coverUrl: serializer.fromJson<String?>(json['coverUrl']),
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
      'chapterNumber': serializer.toJson<int>(chapterNumber),
      'hasMultipleChapters': serializer.toJson<bool>(hasMultipleChapters),
      'title': serializer.toJson<String>(title),
      'comicTitle': serializer.toJson<String?>(comicTitle),
      'summaryJson': serializer.toJson<String?>(summaryJson),
      'coverUrl': serializer.toJson<String?>(coverUrl),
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
    int? chapterNumber,
    bool? hasMultipleChapters,
    String? title,
    Value<String?> comicTitle = const Value.absent(),
    Value<String?> summaryJson = const Value.absent(),
    Value<String?> coverUrl = const Value.absent(),
    int? pageCount,
    int? pageIndex,
    double? pageOffset,
    bool? completed,
    int? lastReadAtMicros,
  }) => HistoryEntry(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    chapterId: chapterId ?? this.chapterId,
    chapterNumber: chapterNumber ?? this.chapterNumber,
    hasMultipleChapters: hasMultipleChapters ?? this.hasMultipleChapters,
    title: title ?? this.title,
    comicTitle: comicTitle.present ? comicTitle.value : this.comicTitle,
    summaryJson: summaryJson.present ? summaryJson.value : this.summaryJson,
    coverUrl: coverUrl.present ? coverUrl.value : this.coverUrl,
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
      chapterNumber: data.chapterNumber.present
          ? data.chapterNumber.value
          : this.chapterNumber,
      hasMultipleChapters: data.hasMultipleChapters.present
          ? data.hasMultipleChapters.value
          : this.hasMultipleChapters,
      title: data.title.present ? data.title.value : this.title,
      comicTitle: data.comicTitle.present
          ? data.comicTitle.value
          : this.comicTitle,
      summaryJson: data.summaryJson.present
          ? data.summaryJson.value
          : this.summaryJson,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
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
          ..write('chapterNumber: $chapterNumber, ')
          ..write('hasMultipleChapters: $hasMultipleChapters, ')
          ..write('title: $title, ')
          ..write('comicTitle: $comicTitle, ')
          ..write('summaryJson: $summaryJson, ')
          ..write('coverUrl: $coverUrl, ')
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
    chapterNumber,
    hasMultipleChapters,
    title,
    comicTitle,
    summaryJson,
    coverUrl,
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
          other.chapterNumber == this.chapterNumber &&
          other.hasMultipleChapters == this.hasMultipleChapters &&
          other.title == this.title &&
          other.comicTitle == this.comicTitle &&
          other.summaryJson == this.summaryJson &&
          other.coverUrl == this.coverUrl &&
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
  final Value<int> chapterNumber;
  final Value<bool> hasMultipleChapters;
  final Value<String> title;
  final Value<String?> comicTitle;
  final Value<String?> summaryJson;
  final Value<String?> coverUrl;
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
    this.chapterNumber = const Value.absent(),
    this.hasMultipleChapters = const Value.absent(),
    this.title = const Value.absent(),
    this.comicTitle = const Value.absent(),
    this.summaryJson = const Value.absent(),
    this.coverUrl = const Value.absent(),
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
    required int chapterNumber,
    required bool hasMultipleChapters,
    required String title,
    this.comicTitle = const Value.absent(),
    this.summaryJson = const Value.absent(),
    this.coverUrl = const Value.absent(),
    required int pageCount,
    required int pageIndex,
    required double pageOffset,
    required bool completed,
    required int lastReadAtMicros,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       comicId = Value(comicId),
       chapterId = Value(chapterId),
       chapterNumber = Value(chapterNumber),
       hasMultipleChapters = Value(hasMultipleChapters),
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
    Expression<int>? chapterNumber,
    Expression<bool>? hasMultipleChapters,
    Expression<String>? title,
    Expression<String>? comicTitle,
    Expression<String>? summaryJson,
    Expression<String>? coverUrl,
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
      if (chapterNumber != null) 'chapter_number': chapterNumber,
      if (hasMultipleChapters != null)
        'has_multiple_chapters': hasMultipleChapters,
      if (title != null) 'title': title,
      if (comicTitle != null) 'comic_title': comicTitle,
      if (summaryJson != null) 'summary_json': summaryJson,
      if (coverUrl != null) 'cover_url': coverUrl,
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
    Value<int>? chapterNumber,
    Value<bool>? hasMultipleChapters,
    Value<String>? title,
    Value<String?>? comicTitle,
    Value<String?>? summaryJson,
    Value<String?>? coverUrl,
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
      chapterNumber: chapterNumber ?? this.chapterNumber,
      hasMultipleChapters: hasMultipleChapters ?? this.hasMultipleChapters,
      title: title ?? this.title,
      comicTitle: comicTitle ?? this.comicTitle,
      summaryJson: summaryJson ?? this.summaryJson,
      coverUrl: coverUrl ?? this.coverUrl,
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
    if (chapterNumber.present) {
      map['chapter_number'] = Variable<int>(chapterNumber.value);
    }
    if (hasMultipleChapters.present) {
      map['has_multiple_chapters'] = Variable<bool>(hasMultipleChapters.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (comicTitle.present) {
      map['comic_title'] = Variable<String>(comicTitle.value);
    }
    if (summaryJson.present) {
      map['summary_json'] = Variable<String>(summaryJson.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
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
          ..write('chapterNumber: $chapterNumber, ')
          ..write('hasMultipleChapters: $hasMultipleChapters, ')
          ..write('title: $title, ')
          ..write('comicTitle: $comicTitle, ')
          ..write('summaryJson: $summaryJson, ')
          ..write('coverUrl: $coverUrl, ')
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

class $ReadLaterComicsTable extends ReadLaterComics
    with TableInfo<$ReadLaterComicsTable, ReadLaterEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadLaterComicsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _summaryJsonMeta = const VerificationMeta(
    'summaryJson',
  );
  @override
  late final GeneratedColumn<String> summaryJson = GeneratedColumn<String>(
    'summary_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMicrosMeta = const VerificationMeta(
    'addedAtMicros',
  );
  @override
  late final GeneratedColumn<int> addedAtMicros = GeneratedColumn<int>(
    'added_at_micros',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    source,
    comicId,
    title,
    summaryJson,
    coverUrl,
    addedAtMicros,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'read_later_comics';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReadLaterEntry> instance, {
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
    if (data.containsKey('summary_json')) {
      context.handle(
        _summaryJsonMeta,
        summaryJson.isAcceptableOrUnknown(
          data['summary_json']!,
          _summaryJsonMeta,
        ),
      );
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('added_at_micros')) {
      context.handle(
        _addedAtMicrosMeta,
        addedAtMicros.isAcceptableOrUnknown(
          data['added_at_micros']!,
          _addedAtMicrosMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_addedAtMicrosMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {source, comicId};
  @override
  ReadLaterEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReadLaterEntry(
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
      summaryJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}summary_json'],
      ),
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      ),
      addedAtMicros: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at_micros'],
      )!,
    );
  }

  @override
  $ReadLaterComicsTable createAlias(String alias) {
    return $ReadLaterComicsTable(attachedDatabase, alias);
  }
}

class ReadLaterEntry extends DataClass implements Insertable<ReadLaterEntry> {
  final String source;
  final String comicId;
  final String title;
  final String? summaryJson;
  final String? coverUrl;
  final int addedAtMicros;
  const ReadLaterEntry({
    required this.source,
    required this.comicId,
    required this.title,
    this.summaryJson,
    this.coverUrl,
    required this.addedAtMicros,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || summaryJson != null) {
      map['summary_json'] = Variable<String>(summaryJson);
    }
    if (!nullToAbsent || coverUrl != null) {
      map['cover_url'] = Variable<String>(coverUrl);
    }
    map['added_at_micros'] = Variable<int>(addedAtMicros);
    return map;
  }

  ReadLaterComicsCompanion toCompanion(bool nullToAbsent) {
    return ReadLaterComicsCompanion(
      source: Value(source),
      comicId: Value(comicId),
      title: Value(title),
      summaryJson: summaryJson == null && nullToAbsent
          ? const Value.absent()
          : Value(summaryJson),
      coverUrl: coverUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverUrl),
      addedAtMicros: Value(addedAtMicros),
    );
  }

  factory ReadLaterEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReadLaterEntry(
      source: serializer.fromJson<String>(json['source']),
      comicId: serializer.fromJson<String>(json['comicId']),
      title: serializer.fromJson<String>(json['title']),
      summaryJson: serializer.fromJson<String?>(json['summaryJson']),
      coverUrl: serializer.fromJson<String?>(json['coverUrl']),
      addedAtMicros: serializer.fromJson<int>(json['addedAtMicros']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'title': serializer.toJson<String>(title),
      'summaryJson': serializer.toJson<String?>(summaryJson),
      'coverUrl': serializer.toJson<String?>(coverUrl),
      'addedAtMicros': serializer.toJson<int>(addedAtMicros),
    };
  }

  ReadLaterEntry copyWith({
    String? source,
    String? comicId,
    String? title,
    Value<String?> summaryJson = const Value.absent(),
    Value<String?> coverUrl = const Value.absent(),
    int? addedAtMicros,
  }) => ReadLaterEntry(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    title: title ?? this.title,
    summaryJson: summaryJson.present ? summaryJson.value : this.summaryJson,
    coverUrl: coverUrl.present ? coverUrl.value : this.coverUrl,
    addedAtMicros: addedAtMicros ?? this.addedAtMicros,
  );
  ReadLaterEntry copyWithCompanion(ReadLaterComicsCompanion data) {
    return ReadLaterEntry(
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      title: data.title.present ? data.title.value : this.title,
      summaryJson: data.summaryJson.present
          ? data.summaryJson.value
          : this.summaryJson,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      addedAtMicros: data.addedAtMicros.present
          ? data.addedAtMicros.value
          : this.addedAtMicros,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReadLaterEntry(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('summaryJson: $summaryJson, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('addedAtMicros: $addedAtMicros')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(source, comicId, title, summaryJson, coverUrl, addedAtMicros);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReadLaterEntry &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.title == this.title &&
          other.summaryJson == this.summaryJson &&
          other.coverUrl == this.coverUrl &&
          other.addedAtMicros == this.addedAtMicros);
}

class ReadLaterComicsCompanion extends UpdateCompanion<ReadLaterEntry> {
  final Value<String> source;
  final Value<String> comicId;
  final Value<String> title;
  final Value<String?> summaryJson;
  final Value<String?> coverUrl;
  final Value<int> addedAtMicros;
  final Value<int> rowid;
  const ReadLaterComicsCompanion({
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.title = const Value.absent(),
    this.summaryJson = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.addedAtMicros = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadLaterComicsCompanion.insert({
    required String source,
    required String comicId,
    required String title,
    this.summaryJson = const Value.absent(),
    this.coverUrl = const Value.absent(),
    required int addedAtMicros,
    this.rowid = const Value.absent(),
  }) : source = Value(source),
       comicId = Value(comicId),
       title = Value(title),
       addedAtMicros = Value(addedAtMicros);
  static Insertable<ReadLaterEntry> custom({
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<String>? title,
    Expression<String>? summaryJson,
    Expression<String>? coverUrl,
    Expression<int>? addedAtMicros,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (title != null) 'title': title,
      if (summaryJson != null) 'summary_json': summaryJson,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (addedAtMicros != null) 'added_at_micros': addedAtMicros,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReadLaterComicsCompanion copyWith({
    Value<String>? source,
    Value<String>? comicId,
    Value<String>? title,
    Value<String?>? summaryJson,
    Value<String?>? coverUrl,
    Value<int>? addedAtMicros,
    Value<int>? rowid,
  }) {
    return ReadLaterComicsCompanion(
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      title: title ?? this.title,
      summaryJson: summaryJson ?? this.summaryJson,
      coverUrl: coverUrl ?? this.coverUrl,
      addedAtMicros: addedAtMicros ?? this.addedAtMicros,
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
    if (summaryJson.present) {
      map['summary_json'] = Variable<String>(summaryJson.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (addedAtMicros.present) {
      map['added_at_micros'] = Variable<int>(addedAtMicros.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadLaterComicsCompanion(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('summaryJson: $summaryJson, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('addedAtMicros: $addedAtMicros, ')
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
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, sortOrder];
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
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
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
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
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
  final int sortOrder;
  const FavoriteList({
    required this.id,
    required this.name,
    required this.sortOrder,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['sort_order'] = Variable<int>(sortOrder);
    return map;
  }

  FavoriteListsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteListsCompanion(
      id: Value(id),
      name: Value(name),
      sortOrder: Value(sortOrder),
    );
  }

  factory FavoriteList.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteList(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  FavoriteList copyWith({int? id, String? name, int? sortOrder}) =>
      FavoriteList(
        id: id ?? this.id,
        name: name ?? this.name,
        sortOrder: sortOrder ?? this.sortOrder,
      );
  FavoriteList copyWithCompanion(FavoriteListsCompanion data) {
    return FavoriteList(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteList(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, sortOrder);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteList &&
          other.id == this.id &&
          other.name == this.name &&
          other.sortOrder == this.sortOrder);
}

class FavoriteListsCompanion extends UpdateCompanion<FavoriteList> {
  final Value<int> id;
  final Value<String> name;
  final Value<int> sortOrder;
  const FavoriteListsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.sortOrder = const Value.absent(),
  });
  FavoriteListsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.sortOrder = const Value.absent(),
  }) : name = Value(name);
  static Insertable<FavoriteList> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<int>? sortOrder,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (sortOrder != null) 'sort_order': sortOrder,
    });
  }

  FavoriteListsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<int>? sortOrder,
  }) {
    return FavoriteListsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
    );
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
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteListsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sortOrder: $sortOrder')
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
  static const VerificationMeta _metadataMeta = const VerificationMeta(
    'metadata',
  );
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
    'metadata',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  List<GeneratedColumn> get $columns => [
    source,
    comicId,
    title,
    metadata,
    addedAt,
  ];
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
    if (data.containsKey('metadata')) {
      context.handle(
        _metadataMeta,
        metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta),
      );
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
      metadata: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata'],
      ),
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
  final String? metadata;
  final int addedAt;
  const FavoriteComic({
    required this.source,
    required this.comicId,
    required this.title,
    this.metadata,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || metadata != null) {
      map['metadata'] = Variable<String>(metadata);
    }
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  FavoriteComicsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteComicsCompanion(
      source: Value(source),
      comicId: Value(comicId),
      title: Value(title),
      metadata: metadata == null && nullToAbsent
          ? const Value.absent()
          : Value(metadata),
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
      metadata: serializer.fromJson<String?>(json['metadata']),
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
      'metadata': serializer.toJson<String?>(metadata),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  FavoriteComic copyWith({
    String? source,
    String? comicId,
    String? title,
    Value<String?> metadata = const Value.absent(),
    int? addedAt,
  }) => FavoriteComic(
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    title: title ?? this.title,
    metadata: metadata.present ? metadata.value : this.metadata,
    addedAt: addedAt ?? this.addedAt,
  );
  FavoriteComic copyWithCompanion(FavoriteComicsCompanion data) {
    return FavoriteComic(
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      title: data.title.present ? data.title.value : this.title,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteComic(')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('metadata: $metadata, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(source, comicId, title, metadata, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteComic &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.title == this.title &&
          other.metadata == this.metadata &&
          other.addedAt == this.addedAt);
}

class FavoriteComicsCompanion extends UpdateCompanion<FavoriteComic> {
  final Value<String> source;
  final Value<String> comicId;
  final Value<String> title;
  final Value<String?> metadata;
  final Value<int> addedAt;
  final Value<int> rowid;
  const FavoriteComicsCompanion({
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.title = const Value.absent(),
    this.metadata = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteComicsCompanion.insert({
    required String source,
    required String comicId,
    required String title,
    this.metadata = const Value.absent(),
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
    Expression<String>? metadata,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (title != null) 'title': title,
      if (metadata != null) 'metadata': metadata,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteComicsCompanion copyWith({
    Value<String>? source,
    Value<String>? comicId,
    Value<String>? title,
    Value<String?>? metadata,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return FavoriteComicsCompanion(
      source: source ?? this.source,
      comicId: comicId ?? this.comicId,
      title: title ?? this.title,
      metadata: metadata ?? this.metadata,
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
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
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
          ..write('metadata: $metadata, ')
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
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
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
  List<GeneratedColumn> get $columns => [
    sortOrder,
    listId,
    source,
    comicId,
    addedAt,
  ];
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
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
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
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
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
  final int sortOrder;
  final int listId;
  final String source;
  final String comicId;
  final int addedAt;
  const FavoriteMembership({
    required this.sortOrder,
    required this.listId,
    required this.source,
    required this.comicId,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['sort_order'] = Variable<int>(sortOrder);
    map['list_id'] = Variable<int>(listId);
    map['source'] = Variable<String>(source);
    map['comic_id'] = Variable<String>(comicId);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  FavoriteMembershipsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteMembershipsCompanion(
      sortOrder: Value(sortOrder),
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
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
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
      'sortOrder': serializer.toJson<int>(sortOrder),
      'listId': serializer.toJson<int>(listId),
      'source': serializer.toJson<String>(source),
      'comicId': serializer.toJson<String>(comicId),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  FavoriteMembership copyWith({
    int? sortOrder,
    int? listId,
    String? source,
    String? comicId,
    int? addedAt,
  }) => FavoriteMembership(
    sortOrder: sortOrder ?? this.sortOrder,
    listId: listId ?? this.listId,
    source: source ?? this.source,
    comicId: comicId ?? this.comicId,
    addedAt: addedAt ?? this.addedAt,
  );
  FavoriteMembership copyWithCompanion(FavoriteMembershipsCompanion data) {
    return FavoriteMembership(
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      listId: data.listId.present ? data.listId.value : this.listId,
      source: data.source.present ? data.source.value : this.source,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteMembership(')
          ..write('sortOrder: $sortOrder, ')
          ..write('listId: $listId, ')
          ..write('source: $source, ')
          ..write('comicId: $comicId, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(sortOrder, listId, source, comicId, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteMembership &&
          other.sortOrder == this.sortOrder &&
          other.listId == this.listId &&
          other.source == this.source &&
          other.comicId == this.comicId &&
          other.addedAt == this.addedAt);
}

class FavoriteMembershipsCompanion extends UpdateCompanion<FavoriteMembership> {
  final Value<int> sortOrder;
  final Value<int> listId;
  final Value<String> source;
  final Value<String> comicId;
  final Value<int> addedAt;
  final Value<int> rowid;
  const FavoriteMembershipsCompanion({
    this.sortOrder = const Value.absent(),
    this.listId = const Value.absent(),
    this.source = const Value.absent(),
    this.comicId = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteMembershipsCompanion.insert({
    this.sortOrder = const Value.absent(),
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
    Expression<int>? sortOrder,
    Expression<int>? listId,
    Expression<String>? source,
    Expression<String>? comicId,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sortOrder != null) 'sort_order': sortOrder,
      if (listId != null) 'list_id': listId,
      if (source != null) 'source': source,
      if (comicId != null) 'comic_id': comicId,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteMembershipsCompanion copyWith({
    Value<int>? sortOrder,
    Value<int>? listId,
    Value<String>? source,
    Value<String>? comicId,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return FavoriteMembershipsCompanion(
      sortOrder: sortOrder ?? this.sortOrder,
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
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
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
          ..write('sortOrder: $sortOrder, ')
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
  static const VerificationMeta _lastVisitedListIdMeta = const VerificationMeta(
    'lastVisitedListId',
  );
  @override
  late final GeneratedColumn<int> lastVisitedListId = GeneratedColumn<int>(
    'last_visited_list_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, lastVisitedListId];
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
    if (data.containsKey('last_visited_list_id')) {
      context.handle(
        _lastVisitedListIdMeta,
        lastVisitedListId.isAcceptableOrUnknown(
          data['last_visited_list_id']!,
          _lastVisitedListIdMeta,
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
      lastVisitedListId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_visited_list_id'],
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
  final int? lastVisitedListId;
  const FavoriteSetting({required this.id, this.lastVisitedListId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || lastVisitedListId != null) {
      map['last_visited_list_id'] = Variable<int>(lastVisitedListId);
    }
    return map;
  }

  FavoriteSettingsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteSettingsCompanion(
      id: Value(id),
      lastVisitedListId: lastVisitedListId == null && nullToAbsent
          ? const Value.absent()
          : Value(lastVisitedListId),
    );
  }

  factory FavoriteSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteSetting(
      id: serializer.fromJson<int>(json['id']),
      lastVisitedListId: serializer.fromJson<int?>(json['lastVisitedListId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'lastVisitedListId': serializer.toJson<int?>(lastVisitedListId),
    };
  }

  FavoriteSetting copyWith({
    int? id,
    Value<int?> lastVisitedListId = const Value.absent(),
  }) => FavoriteSetting(
    id: id ?? this.id,
    lastVisitedListId: lastVisitedListId.present
        ? lastVisitedListId.value
        : this.lastVisitedListId,
  );
  FavoriteSetting copyWithCompanion(FavoriteSettingsCompanion data) {
    return FavoriteSetting(
      id: data.id.present ? data.id.value : this.id,
      lastVisitedListId: data.lastVisitedListId.present
          ? data.lastVisitedListId.value
          : this.lastVisitedListId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteSetting(')
          ..write('id: $id, ')
          ..write('lastVisitedListId: $lastVisitedListId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, lastVisitedListId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteSetting &&
          other.id == this.id &&
          other.lastVisitedListId == this.lastVisitedListId);
}

class FavoriteSettingsCompanion extends UpdateCompanion<FavoriteSetting> {
  final Value<int> id;
  final Value<int?> lastVisitedListId;
  const FavoriteSettingsCompanion({
    this.id = const Value.absent(),
    this.lastVisitedListId = const Value.absent(),
  });
  FavoriteSettingsCompanion.insert({
    this.id = const Value.absent(),
    this.lastVisitedListId = const Value.absent(),
  });
  static Insertable<FavoriteSetting> custom({
    Expression<int>? id,
    Expression<int>? lastVisitedListId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (lastVisitedListId != null) 'last_visited_list_id': lastVisitedListId,
    });
  }

  FavoriteSettingsCompanion copyWith({
    Value<int>? id,
    Value<int?>? lastVisitedListId,
  }) {
    return FavoriteSettingsCompanion(
      id: id ?? this.id,
      lastVisitedListId: lastVisitedListId ?? this.lastVisitedListId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (lastVisitedListId.present) {
      map['last_visited_list_id'] = Variable<int>(lastVisitedListId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteSettingsCompanion(')
          ..write('id: $id, ')
          ..write('lastVisitedListId: $lastVisitedListId')
          ..write(')'))
        .toString();
  }
}

class $FavoriteViewsTable extends FavoriteViews
    with TableInfo<$FavoriteViewsTable, FavoriteView> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteViewsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataMeta = const VerificationMeta('data');
  @override
  late final GeneratedColumn<String> data = GeneratedColumn<String>(
    'data',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, data];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_views';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteView> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('data')) {
      context.handle(
        _dataMeta,
        this.data.isAcceptableOrUnknown(data['data']!, _dataMeta),
      );
    } else if (isInserting) {
      context.missing(_dataMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  FavoriteView map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteView(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      data: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data'],
      )!,
    );
  }

  @override
  $FavoriteViewsTable createAlias(String alias) {
    return $FavoriteViewsTable(attachedDatabase, alias);
  }
}

class FavoriteView extends DataClass implements Insertable<FavoriteView> {
  final String key;
  final String data;
  const FavoriteView({required this.key, required this.data});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['data'] = Variable<String>(data);
    return map;
  }

  FavoriteViewsCompanion toCompanion(bool nullToAbsent) {
    return FavoriteViewsCompanion(key: Value(key), data: Value(data));
  }

  factory FavoriteView.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteView(
      key: serializer.fromJson<String>(json['key']),
      data: serializer.fromJson<String>(json['data']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'data': serializer.toJson<String>(data),
    };
  }

  FavoriteView copyWith({String? key, String? data}) =>
      FavoriteView(key: key ?? this.key, data: data ?? this.data);
  FavoriteView copyWithCompanion(FavoriteViewsCompanion data) {
    return FavoriteView(
      key: data.key.present ? data.key.value : this.key,
      data: data.data.present ? data.data.value : this.data,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteView(')
          ..write('key: $key, ')
          ..write('data: $data')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, data);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteView &&
          other.key == this.key &&
          other.data == this.data);
}

class FavoriteViewsCompanion extends UpdateCompanion<FavoriteView> {
  final Value<String> key;
  final Value<String> data;
  final Value<int> rowid;
  const FavoriteViewsCompanion({
    this.key = const Value.absent(),
    this.data = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteViewsCompanion.insert({
    required String key,
    required String data,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       data = Value(data);
  static Insertable<FavoriteView> custom({
    Expression<String>? key,
    Expression<String>? data,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (data != null) 'data': data,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteViewsCompanion copyWith({
    Value<String>? key,
    Value<String>? data,
    Value<int>? rowid,
  }) {
    return FavoriteViewsCompanion(
      key: key ?? this.key,
      data: data ?? this.data,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (data.present) {
      map['data'] = Variable<String>(data.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteViewsCompanion(')
          ..write('key: $key, ')
          ..write('data: $data, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SourcesTable extends Sources
    with TableInfo<$SourcesTable, SourceRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SourcesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _manifestJsonMeta = const VerificationMeta(
    'manifestJson',
  );
  @override
  late final GeneratedColumn<String> manifestJson = GeneratedColumn<String>(
    'manifest_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scriptNameMeta = const VerificationMeta(
    'scriptName',
  );
  @override
  late final GeneratedColumn<String> scriptName = GeneratedColumn<String>(
    'script_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _repositoryUrlMeta = const VerificationMeta(
    'repositoryUrl',
  );
  @override
  late final GeneratedColumn<String> repositoryUrl = GeneratedColumn<String>(
    'repository_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    manifestJson,
    scriptName,
    enabled,
    sortOrder,
    repositoryUrl,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sources';
  @override
  VerificationContext validateIntegrity(
    Insertable<SourceRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('manifest_json')) {
      context.handle(
        _manifestJsonMeta,
        manifestJson.isAcceptableOrUnknown(
          data['manifest_json']!,
          _manifestJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_manifestJsonMeta);
    }
    if (data.containsKey('script_name')) {
      context.handle(
        _scriptNameMeta,
        scriptName.isAcceptableOrUnknown(data['script_name']!, _scriptNameMeta),
      );
    } else if (isInserting) {
      context.missing(_scriptNameMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('repository_url')) {
      context.handle(
        _repositoryUrlMeta,
        repositoryUrl.isAcceptableOrUnknown(
          data['repository_url']!,
          _repositoryUrlMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SourceRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SourceRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      manifestJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}manifest_json'],
      )!,
      scriptName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}script_name'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      repositoryUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}repository_url'],
      ),
    );
  }

  @override
  $SourcesTable createAlias(String alias) {
    return $SourcesTable(attachedDatabase, alias);
  }
}

class SourceRecord extends DataClass implements Insertable<SourceRecord> {
  final String id;
  final String manifestJson;
  final String scriptName;
  final bool enabled;
  final int sortOrder;
  final String? repositoryUrl;
  const SourceRecord({
    required this.id,
    required this.manifestJson,
    required this.scriptName,
    required this.enabled,
    required this.sortOrder,
    this.repositoryUrl,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['manifest_json'] = Variable<String>(manifestJson);
    map['script_name'] = Variable<String>(scriptName);
    map['enabled'] = Variable<bool>(enabled);
    map['sort_order'] = Variable<int>(sortOrder);
    if (!nullToAbsent || repositoryUrl != null) {
      map['repository_url'] = Variable<String>(repositoryUrl);
    }
    return map;
  }

  SourcesCompanion toCompanion(bool nullToAbsent) {
    return SourcesCompanion(
      id: Value(id),
      manifestJson: Value(manifestJson),
      scriptName: Value(scriptName),
      enabled: Value(enabled),
      sortOrder: Value(sortOrder),
      repositoryUrl: repositoryUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(repositoryUrl),
    );
  }

  factory SourceRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SourceRecord(
      id: serializer.fromJson<String>(json['id']),
      manifestJson: serializer.fromJson<String>(json['manifestJson']),
      scriptName: serializer.fromJson<String>(json['scriptName']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      repositoryUrl: serializer.fromJson<String?>(json['repositoryUrl']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'manifestJson': serializer.toJson<String>(manifestJson),
      'scriptName': serializer.toJson<String>(scriptName),
      'enabled': serializer.toJson<bool>(enabled),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'repositoryUrl': serializer.toJson<String?>(repositoryUrl),
    };
  }

  SourceRecord copyWith({
    String? id,
    String? manifestJson,
    String? scriptName,
    bool? enabled,
    int? sortOrder,
    Value<String?> repositoryUrl = const Value.absent(),
  }) => SourceRecord(
    id: id ?? this.id,
    manifestJson: manifestJson ?? this.manifestJson,
    scriptName: scriptName ?? this.scriptName,
    enabled: enabled ?? this.enabled,
    sortOrder: sortOrder ?? this.sortOrder,
    repositoryUrl: repositoryUrl.present
        ? repositoryUrl.value
        : this.repositoryUrl,
  );
  SourceRecord copyWithCompanion(SourcesCompanion data) {
    return SourceRecord(
      id: data.id.present ? data.id.value : this.id,
      manifestJson: data.manifestJson.present
          ? data.manifestJson.value
          : this.manifestJson,
      scriptName: data.scriptName.present
          ? data.scriptName.value
          : this.scriptName,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      repositoryUrl: data.repositoryUrl.present
          ? data.repositoryUrl.value
          : this.repositoryUrl,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SourceRecord(')
          ..write('id: $id, ')
          ..write('manifestJson: $manifestJson, ')
          ..write('scriptName: $scriptName, ')
          ..write('enabled: $enabled, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('repositoryUrl: $repositoryUrl')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    manifestJson,
    scriptName,
    enabled,
    sortOrder,
    repositoryUrl,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SourceRecord &&
          other.id == this.id &&
          other.manifestJson == this.manifestJson &&
          other.scriptName == this.scriptName &&
          other.enabled == this.enabled &&
          other.sortOrder == this.sortOrder &&
          other.repositoryUrl == this.repositoryUrl);
}

class SourcesCompanion extends UpdateCompanion<SourceRecord> {
  final Value<String> id;
  final Value<String> manifestJson;
  final Value<String> scriptName;
  final Value<bool> enabled;
  final Value<int> sortOrder;
  final Value<String?> repositoryUrl;
  final Value<int> rowid;
  const SourcesCompanion({
    this.id = const Value.absent(),
    this.manifestJson = const Value.absent(),
    this.scriptName = const Value.absent(),
    this.enabled = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.repositoryUrl = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SourcesCompanion.insert({
    required String id,
    required String manifestJson,
    required String scriptName,
    this.enabled = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.repositoryUrl = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       manifestJson = Value(manifestJson),
       scriptName = Value(scriptName);
  static Insertable<SourceRecord> custom({
    Expression<String>? id,
    Expression<String>? manifestJson,
    Expression<String>? scriptName,
    Expression<bool>? enabled,
    Expression<int>? sortOrder,
    Expression<String>? repositoryUrl,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (manifestJson != null) 'manifest_json': manifestJson,
      if (scriptName != null) 'script_name': scriptName,
      if (enabled != null) 'enabled': enabled,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (repositoryUrl != null) 'repository_url': repositoryUrl,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SourcesCompanion copyWith({
    Value<String>? id,
    Value<String>? manifestJson,
    Value<String>? scriptName,
    Value<bool>? enabled,
    Value<int>? sortOrder,
    Value<String?>? repositoryUrl,
    Value<int>? rowid,
  }) {
    return SourcesCompanion(
      id: id ?? this.id,
      manifestJson: manifestJson ?? this.manifestJson,
      scriptName: scriptName ?? this.scriptName,
      enabled: enabled ?? this.enabled,
      sortOrder: sortOrder ?? this.sortOrder,
      repositoryUrl: repositoryUrl ?? this.repositoryUrl,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (manifestJson.present) {
      map['manifest_json'] = Variable<String>(manifestJson.value);
    }
    if (scriptName.present) {
      map['script_name'] = Variable<String>(scriptName.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (repositoryUrl.present) {
      map['repository_url'] = Variable<String>(repositoryUrl.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SourcesCompanion(')
          ..write('id: $id, ')
          ..write('manifestJson: $manifestJson, ')
          ..write('scriptName: $scriptName, ')
          ..write('enabled: $enabled, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('repositoryUrl: $repositoryUrl, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SourceRepositoriesTable extends SourceRepositories
    with TableInfo<$SourceRepositoriesTable, SourceRepositoryRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SourceRepositoriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _urlMeta = const VerificationMeta('url');
  @override
  late final GeneratedColumn<String> url = GeneratedColumn<String>(
    'url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _homepageMeta = const VerificationMeta(
    'homepage',
  );
  @override
  late final GeneratedColumn<String> homepage = GeneratedColumn<String>(
    'homepage',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  List<GeneratedColumn> get $columns => [
    url,
    name,
    description,
    homepage,
    addedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'source_repositories';
  @override
  VerificationContext validateIntegrity(
    Insertable<SourceRepositoryRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('url')) {
      context.handle(
        _urlMeta,
        url.isAcceptableOrUnknown(data['url']!, _urlMeta),
      );
    } else if (isInserting) {
      context.missing(_urlMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('homepage')) {
      context.handle(
        _homepageMeta,
        homepage.isAcceptableOrUnknown(data['homepage']!, _homepageMeta),
      );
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
  Set<GeneratedColumn> get $primaryKey => {url};
  @override
  SourceRepositoryRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SourceRepositoryRecord(
      url: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}url'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      ),
      homepage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}homepage'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $SourceRepositoriesTable createAlias(String alias) {
    return $SourceRepositoriesTable(attachedDatabase, alias);
  }
}

class SourceRepositoryRecord extends DataClass
    implements Insertable<SourceRepositoryRecord> {
  final String url;
  final String name;
  final String? description;
  final String? homepage;
  final int addedAt;
  const SourceRepositoryRecord({
    required this.url,
    required this.name,
    this.description,
    this.homepage,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['url'] = Variable<String>(url);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || description != null) {
      map['description'] = Variable<String>(description);
    }
    if (!nullToAbsent || homepage != null) {
      map['homepage'] = Variable<String>(homepage);
    }
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  SourceRepositoriesCompanion toCompanion(bool nullToAbsent) {
    return SourceRepositoriesCompanion(
      url: Value(url),
      name: Value(name),
      description: description == null && nullToAbsent
          ? const Value.absent()
          : Value(description),
      homepage: homepage == null && nullToAbsent
          ? const Value.absent()
          : Value(homepage),
      addedAt: Value(addedAt),
    );
  }

  factory SourceRepositoryRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SourceRepositoryRecord(
      url: serializer.fromJson<String>(json['url']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String?>(json['description']),
      homepage: serializer.fromJson<String?>(json['homepage']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'url': serializer.toJson<String>(url),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String?>(description),
      'homepage': serializer.toJson<String?>(homepage),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  SourceRepositoryRecord copyWith({
    String? url,
    String? name,
    Value<String?> description = const Value.absent(),
    Value<String?> homepage = const Value.absent(),
    int? addedAt,
  }) => SourceRepositoryRecord(
    url: url ?? this.url,
    name: name ?? this.name,
    description: description.present ? description.value : this.description,
    homepage: homepage.present ? homepage.value : this.homepage,
    addedAt: addedAt ?? this.addedAt,
  );
  SourceRepositoryRecord copyWithCompanion(SourceRepositoriesCompanion data) {
    return SourceRepositoryRecord(
      url: data.url.present ? data.url.value : this.url,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      homepage: data.homepage.present ? data.homepage.value : this.homepage,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SourceRepositoryRecord(')
          ..write('url: $url, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('homepage: $homepage, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(url, name, description, homepage, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SourceRepositoryRecord &&
          other.url == this.url &&
          other.name == this.name &&
          other.description == this.description &&
          other.homepage == this.homepage &&
          other.addedAt == this.addedAt);
}

class SourceRepositoriesCompanion
    extends UpdateCompanion<SourceRepositoryRecord> {
  final Value<String> url;
  final Value<String> name;
  final Value<String?> description;
  final Value<String?> homepage;
  final Value<int> addedAt;
  final Value<int> rowid;
  const SourceRepositoriesCompanion({
    this.url = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.homepage = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SourceRepositoriesCompanion.insert({
    required String url,
    required String name,
    this.description = const Value.absent(),
    this.homepage = const Value.absent(),
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : url = Value(url),
       name = Value(name),
       addedAt = Value(addedAt);
  static Insertable<SourceRepositoryRecord> custom({
    Expression<String>? url,
    Expression<String>? name,
    Expression<String>? description,
    Expression<String>? homepage,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (url != null) 'url': url,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (homepage != null) 'homepage': homepage,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SourceRepositoriesCompanion copyWith({
    Value<String>? url,
    Value<String>? name,
    Value<String?>? description,
    Value<String?>? homepage,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return SourceRepositoriesCompanion(
      url: url ?? this.url,
      name: name ?? this.name,
      description: description ?? this.description,
      homepage: homepage ?? this.homepage,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (url.present) {
      map['url'] = Variable<String>(url.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (homepage.present) {
      map['homepage'] = Variable<String>(homepage.value);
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
    return (StringBuffer('SourceRepositoriesCompanion(')
          ..write('url: $url, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('homepage: $homepage, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SourceSettingsTable extends SourceSettings
    with TableInfo<$SourceSettingsTable, SourceSettingRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SourceSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueJsonMeta = const VerificationMeta(
    'valueJson',
  );
  @override
  late final GeneratedColumn<String> valueJson = GeneratedColumn<String>(
    'value_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _secretMeta = const VerificationMeta('secret');
  @override
  late final GeneratedColumn<bool> secret = GeneratedColumn<bool>(
    'secret',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("secret" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [sourceId, key, valueJson, secret];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'source_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<SourceSettingRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value_json')) {
      context.handle(
        _valueJsonMeta,
        valueJson.isAcceptableOrUnknown(data['value_json']!, _valueJsonMeta),
      );
    }
    if (data.containsKey('secret')) {
      context.handle(
        _secretMeta,
        secret.isAcceptableOrUnknown(data['secret']!, _secretMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {sourceId, key};
  @override
  SourceSettingRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SourceSettingRecord(
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      )!,
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      valueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value_json'],
      ),
      secret: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}secret'],
      )!,
    );
  }

  @override
  $SourceSettingsTable createAlias(String alias) {
    return $SourceSettingsTable(attachedDatabase, alias);
  }
}

class SourceSettingRecord extends DataClass
    implements Insertable<SourceSettingRecord> {
  final String sourceId;
  final String key;
  final String? valueJson;
  final bool secret;
  const SourceSettingRecord({
    required this.sourceId,
    required this.key,
    this.valueJson,
    required this.secret,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source_id'] = Variable<String>(sourceId);
    map['key'] = Variable<String>(key);
    if (!nullToAbsent || valueJson != null) {
      map['value_json'] = Variable<String>(valueJson);
    }
    map['secret'] = Variable<bool>(secret);
    return map;
  }

  SourceSettingsCompanion toCompanion(bool nullToAbsent) {
    return SourceSettingsCompanion(
      sourceId: Value(sourceId),
      key: Value(key),
      valueJson: valueJson == null && nullToAbsent
          ? const Value.absent()
          : Value(valueJson),
      secret: Value(secret),
    );
  }

  factory SourceSettingRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SourceSettingRecord(
      sourceId: serializer.fromJson<String>(json['sourceId']),
      key: serializer.fromJson<String>(json['key']),
      valueJson: serializer.fromJson<String?>(json['valueJson']),
      secret: serializer.fromJson<bool>(json['secret']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sourceId': serializer.toJson<String>(sourceId),
      'key': serializer.toJson<String>(key),
      'valueJson': serializer.toJson<String?>(valueJson),
      'secret': serializer.toJson<bool>(secret),
    };
  }

  SourceSettingRecord copyWith({
    String? sourceId,
    String? key,
    Value<String?> valueJson = const Value.absent(),
    bool? secret,
  }) => SourceSettingRecord(
    sourceId: sourceId ?? this.sourceId,
    key: key ?? this.key,
    valueJson: valueJson.present ? valueJson.value : this.valueJson,
    secret: secret ?? this.secret,
  );
  SourceSettingRecord copyWithCompanion(SourceSettingsCompanion data) {
    return SourceSettingRecord(
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      key: data.key.present ? data.key.value : this.key,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
      secret: data.secret.present ? data.secret.value : this.secret,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SourceSettingRecord(')
          ..write('sourceId: $sourceId, ')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('secret: $secret')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(sourceId, key, valueJson, secret);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SourceSettingRecord &&
          other.sourceId == this.sourceId &&
          other.key == this.key &&
          other.valueJson == this.valueJson &&
          other.secret == this.secret);
}

class SourceSettingsCompanion extends UpdateCompanion<SourceSettingRecord> {
  final Value<String> sourceId;
  final Value<String> key;
  final Value<String?> valueJson;
  final Value<bool> secret;
  final Value<int> rowid;
  const SourceSettingsCompanion({
    this.sourceId = const Value.absent(),
    this.key = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.secret = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SourceSettingsCompanion.insert({
    required String sourceId,
    required String key,
    this.valueJson = const Value.absent(),
    this.secret = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : sourceId = Value(sourceId),
       key = Value(key);
  static Insertable<SourceSettingRecord> custom({
    Expression<String>? sourceId,
    Expression<String>? key,
    Expression<String>? valueJson,
    Expression<bool>? secret,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sourceId != null) 'source_id': sourceId,
      if (key != null) 'key': key,
      if (valueJson != null) 'value_json': valueJson,
      if (secret != null) 'secret': secret,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SourceSettingsCompanion copyWith({
    Value<String>? sourceId,
    Value<String>? key,
    Value<String?>? valueJson,
    Value<bool>? secret,
    Value<int>? rowid,
  }) {
    return SourceSettingsCompanion(
      sourceId: sourceId ?? this.sourceId,
      key: key ?? this.key,
      valueJson: valueJson ?? this.valueJson,
      secret: secret ?? this.secret,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (valueJson.present) {
      map['value_json'] = Variable<String>(valueJson.value);
    }
    if (secret.present) {
      map['secret'] = Variable<bool>(secret.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SourceSettingsCompanion(')
          ..write('sourceId: $sourceId, ')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('secret: $secret, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SourceStateTable extends SourceState
    with TableInfo<$SourceStateTable, SourceStateRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SourceStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueJsonMeta = const VerificationMeta(
    'valueJson',
  );
  @override
  late final GeneratedColumn<String> valueJson = GeneratedColumn<String>(
    'value_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [sourceId, key, valueJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'source_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SourceStateRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value_json')) {
      context.handle(
        _valueJsonMeta,
        valueJson.isAcceptableOrUnknown(data['value_json']!, _valueJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_valueJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {sourceId, key};
  @override
  SourceStateRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SourceStateRecord(
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      )!,
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      valueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value_json'],
      )!,
    );
  }

  @override
  $SourceStateTable createAlias(String alias) {
    return $SourceStateTable(attachedDatabase, alias);
  }
}

class SourceStateRecord extends DataClass
    implements Insertable<SourceStateRecord> {
  final String sourceId;
  final String key;
  final String valueJson;
  const SourceStateRecord({
    required this.sourceId,
    required this.key,
    required this.valueJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source_id'] = Variable<String>(sourceId);
    map['key'] = Variable<String>(key);
    map['value_json'] = Variable<String>(valueJson);
    return map;
  }

  SourceStateCompanion toCompanion(bool nullToAbsent) {
    return SourceStateCompanion(
      sourceId: Value(sourceId),
      key: Value(key),
      valueJson: Value(valueJson),
    );
  }

  factory SourceStateRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SourceStateRecord(
      sourceId: serializer.fromJson<String>(json['sourceId']),
      key: serializer.fromJson<String>(json['key']),
      valueJson: serializer.fromJson<String>(json['valueJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sourceId': serializer.toJson<String>(sourceId),
      'key': serializer.toJson<String>(key),
      'valueJson': serializer.toJson<String>(valueJson),
    };
  }

  SourceStateRecord copyWith({
    String? sourceId,
    String? key,
    String? valueJson,
  }) => SourceStateRecord(
    sourceId: sourceId ?? this.sourceId,
    key: key ?? this.key,
    valueJson: valueJson ?? this.valueJson,
  );
  SourceStateRecord copyWithCompanion(SourceStateCompanion data) {
    return SourceStateRecord(
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      key: data.key.present ? data.key.value : this.key,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SourceStateRecord(')
          ..write('sourceId: $sourceId, ')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(sourceId, key, valueJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SourceStateRecord &&
          other.sourceId == this.sourceId &&
          other.key == this.key &&
          other.valueJson == this.valueJson);
}

class SourceStateCompanion extends UpdateCompanion<SourceStateRecord> {
  final Value<String> sourceId;
  final Value<String> key;
  final Value<String> valueJson;
  final Value<int> rowid;
  const SourceStateCompanion({
    this.sourceId = const Value.absent(),
    this.key = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SourceStateCompanion.insert({
    required String sourceId,
    required String key,
    required String valueJson,
    this.rowid = const Value.absent(),
  }) : sourceId = Value(sourceId),
       key = Value(key),
       valueJson = Value(valueJson);
  static Insertable<SourceStateRecord> custom({
    Expression<String>? sourceId,
    Expression<String>? key,
    Expression<String>? valueJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sourceId != null) 'source_id': sourceId,
      if (key != null) 'key': key,
      if (valueJson != null) 'value_json': valueJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SourceStateCompanion copyWith({
    Value<String>? sourceId,
    Value<String>? key,
    Value<String>? valueJson,
    Value<int>? rowid,
  }) {
    return SourceStateCompanion(
      sourceId: sourceId ?? this.sourceId,
      key: key ?? this.key,
      valueJson: valueJson ?? this.valueJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (valueJson.present) {
      map['value_json'] = Variable<String>(valueJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SourceStateCompanion(')
          ..write('sourceId: $sourceId, ')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DownloadTasksTable extends DownloadTasks
    with TableInfo<$DownloadTasksTable, DownloadTaskRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DownloadTasksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _metadataMeta = const VerificationMeta(
    'metadata',
  );
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
    'metadata',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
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
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _errorMeta = const VerificationMeta('error');
  @override
  late final GeneratedColumn<String> error = GeneratedColumn<String>(
    'error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, metadata, state, pageCount, error];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'download_tasks';
  @override
  VerificationContext validateIntegrity(
    Insertable<DownloadTaskRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('metadata')) {
      context.handle(
        _metadataMeta,
        metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta),
      );
    } else if (isInserting) {
      context.missing(_metadataMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    }
    if (data.containsKey('error')) {
      context.handle(
        _errorMeta,
        error.isAcceptableOrUnknown(data['error']!, _errorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DownloadTaskRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DownloadTaskRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      metadata: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
      error: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error'],
      ),
    );
  }

  @override
  $DownloadTasksTable createAlias(String alias) {
    return $DownloadTasksTable(attachedDatabase, alias);
  }
}

class DownloadTaskRecord extends DataClass
    implements Insertable<DownloadTaskRecord> {
  final String id;
  final String metadata;
  final String state;
  final int pageCount;
  final String? error;
  const DownloadTaskRecord({
    required this.id,
    required this.metadata,
    required this.state,
    required this.pageCount,
    this.error,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['metadata'] = Variable<String>(metadata);
    map['state'] = Variable<String>(state);
    map['page_count'] = Variable<int>(pageCount);
    if (!nullToAbsent || error != null) {
      map['error'] = Variable<String>(error);
    }
    return map;
  }

  DownloadTasksCompanion toCompanion(bool nullToAbsent) {
    return DownloadTasksCompanion(
      id: Value(id),
      metadata: Value(metadata),
      state: Value(state),
      pageCount: Value(pageCount),
      error: error == null && nullToAbsent
          ? const Value.absent()
          : Value(error),
    );
  }

  factory DownloadTaskRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DownloadTaskRecord(
      id: serializer.fromJson<String>(json['id']),
      metadata: serializer.fromJson<String>(json['metadata']),
      state: serializer.fromJson<String>(json['state']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
      error: serializer.fromJson<String?>(json['error']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'metadata': serializer.toJson<String>(metadata),
      'state': serializer.toJson<String>(state),
      'pageCount': serializer.toJson<int>(pageCount),
      'error': serializer.toJson<String?>(error),
    };
  }

  DownloadTaskRecord copyWith({
    String? id,
    String? metadata,
    String? state,
    int? pageCount,
    Value<String?> error = const Value.absent(),
  }) => DownloadTaskRecord(
    id: id ?? this.id,
    metadata: metadata ?? this.metadata,
    state: state ?? this.state,
    pageCount: pageCount ?? this.pageCount,
    error: error.present ? error.value : this.error,
  );
  DownloadTaskRecord copyWithCompanion(DownloadTasksCompanion data) {
    return DownloadTaskRecord(
      id: data.id.present ? data.id.value : this.id,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
      state: data.state.present ? data.state.value : this.state,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      error: data.error.present ? data.error.value : this.error,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DownloadTaskRecord(')
          ..write('id: $id, ')
          ..write('metadata: $metadata, ')
          ..write('state: $state, ')
          ..write('pageCount: $pageCount, ')
          ..write('error: $error')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, metadata, state, pageCount, error);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DownloadTaskRecord &&
          other.id == this.id &&
          other.metadata == this.metadata &&
          other.state == this.state &&
          other.pageCount == this.pageCount &&
          other.error == this.error);
}

class DownloadTasksCompanion extends UpdateCompanion<DownloadTaskRecord> {
  final Value<String> id;
  final Value<String> metadata;
  final Value<String> state;
  final Value<int> pageCount;
  final Value<String?> error;
  final Value<int> rowid;
  const DownloadTasksCompanion({
    this.id = const Value.absent(),
    this.metadata = const Value.absent(),
    this.state = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.error = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DownloadTasksCompanion.insert({
    required String id,
    required String metadata,
    required String state,
    this.pageCount = const Value.absent(),
    this.error = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       metadata = Value(metadata),
       state = Value(state);
  static Insertable<DownloadTaskRecord> custom({
    Expression<String>? id,
    Expression<String>? metadata,
    Expression<String>? state,
    Expression<int>? pageCount,
    Expression<String>? error,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (metadata != null) 'metadata': metadata,
      if (state != null) 'state': state,
      if (pageCount != null) 'page_count': pageCount,
      if (error != null) 'error': error,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DownloadTasksCompanion copyWith({
    Value<String>? id,
    Value<String>? metadata,
    Value<String>? state,
    Value<int>? pageCount,
    Value<String?>? error,
    Value<int>? rowid,
  }) {
    return DownloadTasksCompanion(
      id: id ?? this.id,
      metadata: metadata ?? this.metadata,
      state: state ?? this.state,
      pageCount: pageCount ?? this.pageCount,
      error: error ?? this.error,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (error.present) {
      map['error'] = Variable<String>(error.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DownloadTasksCompanion(')
          ..write('id: $id, ')
          ..write('metadata: $metadata, ')
          ..write('state: $state, ')
          ..write('pageCount: $pageCount, ')
          ..write('error: $error, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DownloadedChaptersTable extends DownloadedChapters
    with TableInfo<$DownloadedChaptersTable, DownloadedChapterRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DownloadedChaptersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _metadataMeta = const VerificationMeta(
    'metadata',
  );
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
    'metadata',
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
  @override
  List<GeneratedColumn> get $columns => [id, metadata, pageCount];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'downloaded_chapters';
  @override
  VerificationContext validateIntegrity(
    Insertable<DownloadedChapterRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('metadata')) {
      context.handle(
        _metadataMeta,
        metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta),
      );
    } else if (isInserting) {
      context.missing(_metadataMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    } else if (isInserting) {
      context.missing(_pageCountMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DownloadedChapterRecord map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DownloadedChapterRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      metadata: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
    );
  }

  @override
  $DownloadedChaptersTable createAlias(String alias) {
    return $DownloadedChaptersTable(attachedDatabase, alias);
  }
}

class DownloadedChapterRecord extends DataClass
    implements Insertable<DownloadedChapterRecord> {
  final String id;
  final String metadata;
  final int pageCount;
  const DownloadedChapterRecord({
    required this.id,
    required this.metadata,
    required this.pageCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['metadata'] = Variable<String>(metadata);
    map['page_count'] = Variable<int>(pageCount);
    return map;
  }

  DownloadedChaptersCompanion toCompanion(bool nullToAbsent) {
    return DownloadedChaptersCompanion(
      id: Value(id),
      metadata: Value(metadata),
      pageCount: Value(pageCount),
    );
  }

  factory DownloadedChapterRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DownloadedChapterRecord(
      id: serializer.fromJson<String>(json['id']),
      metadata: serializer.fromJson<String>(json['metadata']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'metadata': serializer.toJson<String>(metadata),
      'pageCount': serializer.toJson<int>(pageCount),
    };
  }

  DownloadedChapterRecord copyWith({
    String? id,
    String? metadata,
    int? pageCount,
  }) => DownloadedChapterRecord(
    id: id ?? this.id,
    metadata: metadata ?? this.metadata,
    pageCount: pageCount ?? this.pageCount,
  );
  DownloadedChapterRecord copyWithCompanion(DownloadedChaptersCompanion data) {
    return DownloadedChapterRecord(
      id: data.id.present ? data.id.value : this.id,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DownloadedChapterRecord(')
          ..write('id: $id, ')
          ..write('metadata: $metadata, ')
          ..write('pageCount: $pageCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, metadata, pageCount);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DownloadedChapterRecord &&
          other.id == this.id &&
          other.metadata == this.metadata &&
          other.pageCount == this.pageCount);
}

class DownloadedChaptersCompanion
    extends UpdateCompanion<DownloadedChapterRecord> {
  final Value<String> id;
  final Value<String> metadata;
  final Value<int> pageCount;
  final Value<int> rowid;
  const DownloadedChaptersCompanion({
    this.id = const Value.absent(),
    this.metadata = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DownloadedChaptersCompanion.insert({
    required String id,
    required String metadata,
    required int pageCount,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       metadata = Value(metadata),
       pageCount = Value(pageCount);
  static Insertable<DownloadedChapterRecord> custom({
    Expression<String>? id,
    Expression<String>? metadata,
    Expression<int>? pageCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (metadata != null) 'metadata': metadata,
      if (pageCount != null) 'page_count': pageCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DownloadedChaptersCompanion copyWith({
    Value<String>? id,
    Value<String>? metadata,
    Value<int>? pageCount,
    Value<int>? rowid,
  }) {
    return DownloadedChaptersCompanion(
      id: id ?? this.id,
      metadata: metadata ?? this.metadata,
      pageCount: pageCount ?? this.pageCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DownloadedChaptersCompanion(')
          ..write('id: $id, ')
          ..write('metadata: $metadata, ')
          ..write('pageCount: $pageCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  late final $FollowingComicsTable followingComics = $FollowingComicsTable(
    this,
  );
  late final $ImageFavoritesTable imageFavorites = $ImageFavoritesTable(this);
  late final $ComicSnapshotsTable comicSnapshots = $ComicSnapshotsTable(this);
  late final $SourceDisplaysTable sourceDisplays = $SourceDisplaysTable(this);
  late final $LocalComicsTable localComics = $LocalComicsTable(this);
  late final $ReadingHistoryTable readingHistory = $ReadingHistoryTable(this);
  late final $ReadLaterComicsTable readLaterComics = $ReadLaterComicsTable(
    this,
  );
  late final $FavoriteListsTable favoriteLists = $FavoriteListsTable(this);
  late final $FavoriteComicsTable favoriteComics = $FavoriteComicsTable(this);
  late final $FavoriteMembershipsTable favoriteMemberships =
      $FavoriteMembershipsTable(this);
  late final $FavoriteSettingsTable favoriteSettings = $FavoriteSettingsTable(
    this,
  );
  late final $FavoriteViewsTable favoriteViews = $FavoriteViewsTable(this);
  late final $SourcesTable sources = $SourcesTable(this);
  late final $SourceRepositoriesTable sourceRepositories =
      $SourceRepositoriesTable(this);
  late final $SourceSettingsTable sourceSettings = $SourceSettingsTable(this);
  late final $SourceStateTable sourceState = $SourceStateTable(this);
  late final $DownloadTasksTable downloadTasks = $DownloadTasksTable(this);
  late final $DownloadedChaptersTable downloadedChapters =
      $DownloadedChaptersTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    followingComics,
    imageFavorites,
    comicSnapshots,
    sourceDisplays,
    localComics,
    readingHistory,
    readLaterComics,
    favoriteLists,
    favoriteComics,
    favoriteMemberships,
    favoriteSettings,
    favoriteViews,
    sources,
    sourceRepositories,
    sourceSettings,
    sourceState,
    downloadTasks,
    downloadedChapters,
  ];
}
