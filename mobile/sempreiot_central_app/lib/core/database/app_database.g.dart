// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $SerialPacketsTable extends SerialPackets
    with TableInfo<$SerialPacketsTable, SerialPacket> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SerialPacketsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _receivedAtMeta =
      const VerificationMeta('receivedAt');
  @override
  late final GeneratedColumn<DateTime> receivedAt = GeneratedColumn<DateTime>(
      'received_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _deviceIdMeta =
      const VerificationMeta('deviceId');
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
      'device_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _rawBytesMeta =
      const VerificationMeta('rawBytes');
  @override
  late final GeneratedColumn<Uint8List> rawBytes = GeneratedColumn<Uint8List>(
      'raw_bytes', aliasedName, false,
      type: DriftSqlType.blob, requiredDuringInsert: true);
  static const VerificationMeta _byteLengthMeta =
      const VerificationMeta('byteLength');
  @override
  late final GeneratedColumn<int> byteLength = GeneratedColumn<int>(
      'byte_length', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _hexPreviewMeta =
      const VerificationMeta('hexPreview');
  @override
  late final GeneratedColumn<String> hexPreview = GeneratedColumn<String>(
      'hex_preview', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [id, receivedAt, deviceId, rawBytes, byteLength, hexPreview];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'serial_packets';
  @override
  VerificationContext validateIntegrity(Insertable<SerialPacket> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('received_at')) {
      context.handle(
          _receivedAtMeta,
          receivedAt.isAcceptableOrUnknown(
              data['received_at']!, _receivedAtMeta));
    } else if (isInserting) {
      context.missing(_receivedAtMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(_deviceIdMeta,
          deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta));
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('raw_bytes')) {
      context.handle(_rawBytesMeta,
          rawBytes.isAcceptableOrUnknown(data['raw_bytes']!, _rawBytesMeta));
    } else if (isInserting) {
      context.missing(_rawBytesMeta);
    }
    if (data.containsKey('byte_length')) {
      context.handle(
          _byteLengthMeta,
          byteLength.isAcceptableOrUnknown(
              data['byte_length']!, _byteLengthMeta));
    } else if (isInserting) {
      context.missing(_byteLengthMeta);
    }
    if (data.containsKey('hex_preview')) {
      context.handle(
          _hexPreviewMeta,
          hexPreview.isAcceptableOrUnknown(
              data['hex_preview']!, _hexPreviewMeta));
    } else if (isInserting) {
      context.missing(_hexPreviewMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SerialPacket map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SerialPacket(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      receivedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}received_at'])!,
      deviceId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_id'])!,
      rawBytes: attachedDatabase.typeMapping
          .read(DriftSqlType.blob, data['${effectivePrefix}raw_bytes'])!,
      byteLength: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}byte_length'])!,
      hexPreview: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}hex_preview'])!,
    );
  }

  @override
  $SerialPacketsTable createAlias(String alias) {
    return $SerialPacketsTable(attachedDatabase, alias);
  }
}

class SerialPacket extends DataClass implements Insertable<SerialPacket> {
  final int id;
  final DateTime receivedAt;
  final String deviceId;
  final Uint8List rawBytes;
  final int byteLength;
  final String hexPreview;
  const SerialPacket(
      {required this.id,
      required this.receivedAt,
      required this.deviceId,
      required this.rawBytes,
      required this.byteLength,
      required this.hexPreview});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['received_at'] = Variable<DateTime>(receivedAt);
    map['device_id'] = Variable<String>(deviceId);
    map['raw_bytes'] = Variable<Uint8List>(rawBytes);
    map['byte_length'] = Variable<int>(byteLength);
    map['hex_preview'] = Variable<String>(hexPreview);
    return map;
  }

  SerialPacketsCompanion toCompanion(bool nullToAbsent) {
    return SerialPacketsCompanion(
      id: Value(id),
      receivedAt: Value(receivedAt),
      deviceId: Value(deviceId),
      rawBytes: Value(rawBytes),
      byteLength: Value(byteLength),
      hexPreview: Value(hexPreview),
    );
  }

  factory SerialPacket.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SerialPacket(
      id: serializer.fromJson<int>(json['id']),
      receivedAt: serializer.fromJson<DateTime>(json['receivedAt']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      rawBytes: serializer.fromJson<Uint8List>(json['rawBytes']),
      byteLength: serializer.fromJson<int>(json['byteLength']),
      hexPreview: serializer.fromJson<String>(json['hexPreview']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'receivedAt': serializer.toJson<DateTime>(receivedAt),
      'deviceId': serializer.toJson<String>(deviceId),
      'rawBytes': serializer.toJson<Uint8List>(rawBytes),
      'byteLength': serializer.toJson<int>(byteLength),
      'hexPreview': serializer.toJson<String>(hexPreview),
    };
  }

  SerialPacket copyWith(
          {int? id,
          DateTime? receivedAt,
          String? deviceId,
          Uint8List? rawBytes,
          int? byteLength,
          String? hexPreview}) =>
      SerialPacket(
        id: id ?? this.id,
        receivedAt: receivedAt ?? this.receivedAt,
        deviceId: deviceId ?? this.deviceId,
        rawBytes: rawBytes ?? this.rawBytes,
        byteLength: byteLength ?? this.byteLength,
        hexPreview: hexPreview ?? this.hexPreview,
      );
  SerialPacket copyWithCompanion(SerialPacketsCompanion data) {
    return SerialPacket(
      id: data.id.present ? data.id.value : this.id,
      receivedAt:
          data.receivedAt.present ? data.receivedAt.value : this.receivedAt,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      rawBytes: data.rawBytes.present ? data.rawBytes.value : this.rawBytes,
      byteLength:
          data.byteLength.present ? data.byteLength.value : this.byteLength,
      hexPreview:
          data.hexPreview.present ? data.hexPreview.value : this.hexPreview,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SerialPacket(')
          ..write('id: $id, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('deviceId: $deviceId, ')
          ..write('rawBytes: $rawBytes, ')
          ..write('byteLength: $byteLength, ')
          ..write('hexPreview: $hexPreview')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, receivedAt, deviceId,
      $driftBlobEquality.hash(rawBytes), byteLength, hexPreview);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SerialPacket &&
          other.id == this.id &&
          other.receivedAt == this.receivedAt &&
          other.deviceId == this.deviceId &&
          $driftBlobEquality.equals(other.rawBytes, this.rawBytes) &&
          other.byteLength == this.byteLength &&
          other.hexPreview == this.hexPreview);
}

class SerialPacketsCompanion extends UpdateCompanion<SerialPacket> {
  final Value<int> id;
  final Value<DateTime> receivedAt;
  final Value<String> deviceId;
  final Value<Uint8List> rawBytes;
  final Value<int> byteLength;
  final Value<String> hexPreview;
  const SerialPacketsCompanion({
    this.id = const Value.absent(),
    this.receivedAt = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.rawBytes = const Value.absent(),
    this.byteLength = const Value.absent(),
    this.hexPreview = const Value.absent(),
  });
  SerialPacketsCompanion.insert({
    this.id = const Value.absent(),
    required DateTime receivedAt,
    required String deviceId,
    required Uint8List rawBytes,
    required int byteLength,
    required String hexPreview,
  })  : receivedAt = Value(receivedAt),
        deviceId = Value(deviceId),
        rawBytes = Value(rawBytes),
        byteLength = Value(byteLength),
        hexPreview = Value(hexPreview);
  static Insertable<SerialPacket> custom({
    Expression<int>? id,
    Expression<DateTime>? receivedAt,
    Expression<String>? deviceId,
    Expression<Uint8List>? rawBytes,
    Expression<int>? byteLength,
    Expression<String>? hexPreview,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (receivedAt != null) 'received_at': receivedAt,
      if (deviceId != null) 'device_id': deviceId,
      if (rawBytes != null) 'raw_bytes': rawBytes,
      if (byteLength != null) 'byte_length': byteLength,
      if (hexPreview != null) 'hex_preview': hexPreview,
    });
  }

  SerialPacketsCompanion copyWith(
      {Value<int>? id,
      Value<DateTime>? receivedAt,
      Value<String>? deviceId,
      Value<Uint8List>? rawBytes,
      Value<int>? byteLength,
      Value<String>? hexPreview}) {
    return SerialPacketsCompanion(
      id: id ?? this.id,
      receivedAt: receivedAt ?? this.receivedAt,
      deviceId: deviceId ?? this.deviceId,
      rawBytes: rawBytes ?? this.rawBytes,
      byteLength: byteLength ?? this.byteLength,
      hexPreview: hexPreview ?? this.hexPreview,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (receivedAt.present) {
      map['received_at'] = Variable<DateTime>(receivedAt.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (rawBytes.present) {
      map['raw_bytes'] = Variable<Uint8List>(rawBytes.value);
    }
    if (byteLength.present) {
      map['byte_length'] = Variable<int>(byteLength.value);
    }
    if (hexPreview.present) {
      map['hex_preview'] = Variable<String>(hexPreview.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SerialPacketsCompanion(')
          ..write('id: $id, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('deviceId: $deviceId, ')
          ..write('rawBytes: $rawBytes, ')
          ..write('byteLength: $byteLength, ')
          ..write('hexPreview: $hexPreview')
          ..write(')'))
        .toString();
  }
}

class $DeviceMetadataTable extends DeviceMetadata
    with TableInfo<$DeviceMetadataTable, DeviceMetadataData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeviceMetadataTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
      'key', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
      'value', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'device_metadata';
  @override
  VerificationContext validateIntegrity(Insertable<DeviceMetadataData> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
          _keyMeta, key.isAcceptableOrUnknown(data['key']!, _keyMeta));
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
          _valueMeta, value.isAcceptableOrUnknown(data['value']!, _valueMeta));
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  DeviceMetadataData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceMetadataData(
      key: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}key'])!,
      value: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}value'])!,
    );
  }

  @override
  $DeviceMetadataTable createAlias(String alias) {
    return $DeviceMetadataTable(attachedDatabase, alias);
  }
}

class DeviceMetadataData extends DataClass
    implements Insertable<DeviceMetadataData> {
  final String key;
  final String value;
  const DeviceMetadataData({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  DeviceMetadataCompanion toCompanion(bool nullToAbsent) {
    return DeviceMetadataCompanion(
      key: Value(key),
      value: Value(value),
    );
  }

  factory DeviceMetadataData.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceMetadataData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  DeviceMetadataData copyWith({String? key, String? value}) =>
      DeviceMetadataData(
        key: key ?? this.key,
        value: value ?? this.value,
      );
  DeviceMetadataData copyWithCompanion(DeviceMetadataCompanion data) {
    return DeviceMetadataData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceMetadataData(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceMetadataData &&
          other.key == this.key &&
          other.value == this.value);
}

class DeviceMetadataCompanion extends UpdateCompanion<DeviceMetadataData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const DeviceMetadataCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeviceMetadataCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  })  : key = Value(key),
        value = Value(value);
  static Insertable<DeviceMetadataData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeviceMetadataCompanion copyWith(
      {Value<String>? key, Value<String>? value, Value<int>? rowid}) {
    return DeviceMetadataCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeviceMetadataCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AuditEventsTable extends AuditEvents
    with TableInfo<$AuditEventsTable, AuditEvent> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AuditEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<DateTime> at = GeneratedColumn<DateTime>(
      'at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _actorMeta = const VerificationMeta('actor');
  @override
  late final GeneratedColumn<String> actor = GeneratedColumn<String>(
      'actor', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
      'action', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _detailMeta = const VerificationMeta('detail');
  @override
  late final GeneratedColumn<String> detail = GeneratedColumn<String>(
      'detail', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [id, at, actor, action, detail];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'audit_events';
  @override
  VerificationContext validateIntegrity(Insertable<AuditEvent> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('actor')) {
      context.handle(
          _actorMeta, actor.isAcceptableOrUnknown(data['actor']!, _actorMeta));
    } else if (isInserting) {
      context.missing(_actorMeta);
    }
    if (data.containsKey('action')) {
      context.handle(_actionMeta,
          action.isAcceptableOrUnknown(data['action']!, _actionMeta));
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('detail')) {
      context.handle(_detailMeta,
          detail.isAcceptableOrUnknown(data['detail']!, _detailMeta));
    } else if (isInserting) {
      context.missing(_detailMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AuditEvent map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AuditEvent(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      at: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}at'])!,
      actor: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}actor'])!,
      action: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}action'])!,
      detail: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}detail'])!,
    );
  }

  @override
  $AuditEventsTable createAlias(String alias) {
    return $AuditEventsTable(attachedDatabase, alias);
  }
}

class AuditEvent extends DataClass implements Insertable<AuditEvent> {
  final int id;
  final DateTime at;
  final String actor;
  final String action;
  final String detail;
  const AuditEvent(
      {required this.id,
      required this.at,
      required this.actor,
      required this.action,
      required this.detail});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['at'] = Variable<DateTime>(at);
    map['actor'] = Variable<String>(actor);
    map['action'] = Variable<String>(action);
    map['detail'] = Variable<String>(detail);
    return map;
  }

  AuditEventsCompanion toCompanion(bool nullToAbsent) {
    return AuditEventsCompanion(
      id: Value(id),
      at: Value(at),
      actor: Value(actor),
      action: Value(action),
      detail: Value(detail),
    );
  }

  factory AuditEvent.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AuditEvent(
      id: serializer.fromJson<int>(json['id']),
      at: serializer.fromJson<DateTime>(json['at']),
      actor: serializer.fromJson<String>(json['actor']),
      action: serializer.fromJson<String>(json['action']),
      detail: serializer.fromJson<String>(json['detail']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'at': serializer.toJson<DateTime>(at),
      'actor': serializer.toJson<String>(actor),
      'action': serializer.toJson<String>(action),
      'detail': serializer.toJson<String>(detail),
    };
  }

  AuditEvent copyWith(
          {int? id,
          DateTime? at,
          String? actor,
          String? action,
          String? detail}) =>
      AuditEvent(
        id: id ?? this.id,
        at: at ?? this.at,
        actor: actor ?? this.actor,
        action: action ?? this.action,
        detail: detail ?? this.detail,
      );
  AuditEvent copyWithCompanion(AuditEventsCompanion data) {
    return AuditEvent(
      id: data.id.present ? data.id.value : this.id,
      at: data.at.present ? data.at.value : this.at,
      actor: data.actor.present ? data.actor.value : this.actor,
      action: data.action.present ? data.action.value : this.action,
      detail: data.detail.present ? data.detail.value : this.detail,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AuditEvent(')
          ..write('id: $id, ')
          ..write('at: $at, ')
          ..write('actor: $actor, ')
          ..write('action: $action, ')
          ..write('detail: $detail')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, at, actor, action, detail);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AuditEvent &&
          other.id == this.id &&
          other.at == this.at &&
          other.actor == this.actor &&
          other.action == this.action &&
          other.detail == this.detail);
}

class AuditEventsCompanion extends UpdateCompanion<AuditEvent> {
  final Value<int> id;
  final Value<DateTime> at;
  final Value<String> actor;
  final Value<String> action;
  final Value<String> detail;
  const AuditEventsCompanion({
    this.id = const Value.absent(),
    this.at = const Value.absent(),
    this.actor = const Value.absent(),
    this.action = const Value.absent(),
    this.detail = const Value.absent(),
  });
  AuditEventsCompanion.insert({
    this.id = const Value.absent(),
    required DateTime at,
    required String actor,
    required String action,
    required String detail,
  })  : at = Value(at),
        actor = Value(actor),
        action = Value(action),
        detail = Value(detail);
  static Insertable<AuditEvent> custom({
    Expression<int>? id,
    Expression<DateTime>? at,
    Expression<String>? actor,
    Expression<String>? action,
    Expression<String>? detail,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (at != null) 'at': at,
      if (actor != null) 'actor': actor,
      if (action != null) 'action': action,
      if (detail != null) 'detail': detail,
    });
  }

  AuditEventsCompanion copyWith(
      {Value<int>? id,
      Value<DateTime>? at,
      Value<String>? actor,
      Value<String>? action,
      Value<String>? detail}) {
    return AuditEventsCompanion(
      id: id ?? this.id,
      at: at ?? this.at,
      actor: actor ?? this.actor,
      action: action ?? this.action,
      detail: detail ?? this.detail,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (at.present) {
      map['at'] = Variable<DateTime>(at.value);
    }
    if (actor.present) {
      map['actor'] = Variable<String>(actor.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (detail.present) {
      map['detail'] = Variable<String>(detail.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AuditEventsCompanion(')
          ..write('id: $id, ')
          ..write('at: $at, ')
          ..write('actor: $actor, ')
          ..write('action: $action, ')
          ..write('detail: $detail')
          ..write(')'))
        .toString();
  }
}

class $MeshDevicesTable extends MeshDevices
    with TableInfo<$MeshDevicesTable, MeshDevice> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MeshDevicesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _macMeta = const VerificationMeta('mac');
  @override
  late final GeneratedColumn<String> mac = GeneratedColumn<String>(
      'mac', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<int> role = GeneratedColumn<int>(
      'role', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(255));
  static const VerificationMeta _layerMeta = const VerificationMeta('layer');
  @override
  late final GeneratedColumn<int> layer = GeneratedColumn<int>(
      'layer', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _parentMacMeta =
      const VerificationMeta('parentMac');
  @override
  late final GeneratedColumn<String> parentMac = GeneratedColumn<String>(
      'parent_mac', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _lastRssiMeta =
      const VerificationMeta('lastRssi');
  @override
  late final GeneratedColumn<int> lastRssi = GeneratedColumn<int>(
      'last_rssi', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _batteryPctMeta =
      const VerificationMeta('batteryPct');
  @override
  late final GeneratedColumn<int> batteryPct = GeneratedColumn<int>(
      'battery_pct', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _dlHeardMeta =
      const VerificationMeta('dlHeard');
  @override
  late final GeneratedColumn<int> dlHeard = GeneratedColumn<int>(
      'dl_heard', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _firstSeenAtMeta =
      const VerificationMeta('firstSeenAt');
  @override
  late final GeneratedColumn<DateTime> firstSeenAt = GeneratedColumn<DateTime>(
      'first_seen_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _lastSeenAtMeta =
      const VerificationMeta('lastSeenAt');
  @override
  late final GeneratedColumn<DateTime> lastSeenAt = GeneratedColumn<DateTime>(
      'last_seen_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _lastHeartbeatAtMeta =
      const VerificationMeta('lastHeartbeatAt');
  @override
  late final GeneratedColumn<DateTime> lastHeartbeatAt =
      GeneratedColumn<DateTime>('last_heartbeat_at', aliasedName, true,
          type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _lastBootCtrMeta =
      const VerificationMeta('lastBootCtr');
  @override
  late final GeneratedColumn<int> lastBootCtr = GeneratedColumn<int>(
      'last_boot_ctr', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _lastMsgCtrMeta =
      const VerificationMeta('lastMsgCtr');
  @override
  late final GeneratedColumn<int> lastMsgCtr = GeneratedColumn<int>(
      'last_msg_ctr', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _supervisionStateMeta =
      const VerificationMeta('supervisionState');
  @override
  late final GeneratedColumn<int> supervisionState = GeneratedColumn<int>(
      'supervision_state', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
      'name', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _zoneIdMeta = const VerificationMeta('zoneId');
  @override
  late final GeneratedColumn<int> zoneId = GeneratedColumn<int>(
      'zone_id', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _addressIdMeta =
      const VerificationMeta('addressId');
  @override
  late final GeneratedColumn<int> addressId = GeneratedColumn<int>(
      'address_id', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _linkKindMeta =
      const VerificationMeta('linkKind');
  @override
  late final GeneratedColumn<int> linkKind = GeneratedColumn<int>(
      'link_kind', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _registryStateMeta =
      const VerificationMeta('registryState');
  @override
  late final GeneratedColumn<String> registryState = GeneratedColumn<String>(
      'registry_state', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _lastDevSeqMeta =
      const VerificationMeta('lastDevSeq');
  @override
  late final GeneratedColumn<int> lastDevSeq = GeneratedColumn<int>(
      'last_dev_seq', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _alarmLatchedMeta =
      const VerificationMeta('alarmLatched');
  @override
  late final GeneratedColumn<int> alarmLatched = GeneratedColumn<int>(
      'alarm_latched', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _alarmLatchedAtMeta =
      const VerificationMeta('alarmLatchedAt');
  @override
  late final GeneratedColumn<DateTime> alarmLatchedAt =
      GeneratedColumn<DateTime>('alarm_latched_at', aliasedName, true,
          type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _alarmCodeMeta =
      const VerificationMeta('alarmCode');
  @override
  late final GeneratedColumn<int> alarmCode = GeneratedColumn<int>(
      'alarm_code', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _alarmTempTenthsMeta =
      const VerificationMeta('alarmTempTenths');
  @override
  late final GeneratedColumn<int> alarmTempTenths = GeneratedColumn<int>(
      'alarm_temp_tenths', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _sensorWetMeta =
      const VerificationMeta('sensorWet');
  @override
  late final GeneratedColumn<int> sensorWet = GeneratedColumn<int>(
      'sensor_wet', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _capsMeta = const VerificationMeta('caps');
  @override
  late final GeneratedColumn<int> caps = GeneratedColumn<int>(
      'caps', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _limitWarningsMeta =
      const VerificationMeta('limitWarnings');
  @override
  late final GeneratedColumn<int> limitWarnings = GeneratedColumn<int>(
      'limit_warnings', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _sounderModeMeta =
      const VerificationMeta('sounderMode');
  @override
  late final GeneratedColumn<int> sounderMode = GeneratedColumn<int>(
      'sounder_mode', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _boardStateMeta =
      const VerificationMeta('boardState');
  @override
  late final GeneratedColumn<int> boardState = GeneratedColumn<int>(
      'board_state', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _boardFlagsMeta =
      const VerificationMeta('boardFlags');
  @override
  late final GeneratedColumn<int> boardFlags = GeneratedColumn<int>(
      'board_flags', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _tableSyncedAtMeta =
      const VerificationMeta('tableSyncedAt');
  @override
  late final GeneratedColumn<DateTime> tableSyncedAt =
      GeneratedColumn<DateTime>('table_synced_at', aliasedName, true,
          type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _parentCandidatesMeta =
      const VerificationMeta('parentCandidates');
  @override
  late final GeneratedColumn<String> parentCandidates = GeneratedColumn<String>(
      'parent_candidates', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _productCodeMeta =
      const VerificationMeta('productCode');
  @override
  late final GeneratedColumn<int> productCode = GeneratedColumn<int>(
      'product_code', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _hwRevMeta = const VerificationMeta('hwRev');
  @override
  late final GeneratedColumn<int> hwRev = GeneratedColumn<int>(
      'hw_rev', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _fwVersionMeta =
      const VerificationMeta('fwVersion');
  @override
  late final GeneratedColumn<String> fwVersion = GeneratedColumn<String>(
      'fw_version', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        mac,
        role,
        layer,
        parentMac,
        lastRssi,
        batteryPct,
        dlHeard,
        firstSeenAt,
        lastSeenAt,
        lastHeartbeatAt,
        lastBootCtr,
        lastMsgCtr,
        supervisionState,
        name,
        zoneId,
        addressId,
        linkKind,
        registryState,
        lastDevSeq,
        alarmLatched,
        alarmLatchedAt,
        alarmCode,
        alarmTempTenths,
        sensorWet,
        caps,
        limitWarnings,
        sounderMode,
        boardState,
        boardFlags,
        tableSyncedAt,
        parentCandidates,
        productCode,
        hwRev,
        fwVersion
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'mesh_devices';
  @override
  VerificationContext validateIntegrity(Insertable<MeshDevice> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('mac')) {
      context.handle(
          _macMeta, mac.isAcceptableOrUnknown(data['mac']!, _macMeta));
    } else if (isInserting) {
      context.missing(_macMeta);
    }
    if (data.containsKey('role')) {
      context.handle(
          _roleMeta, role.isAcceptableOrUnknown(data['role']!, _roleMeta));
    }
    if (data.containsKey('layer')) {
      context.handle(
          _layerMeta, layer.isAcceptableOrUnknown(data['layer']!, _layerMeta));
    }
    if (data.containsKey('parent_mac')) {
      context.handle(_parentMacMeta,
          parentMac.isAcceptableOrUnknown(data['parent_mac']!, _parentMacMeta));
    }
    if (data.containsKey('last_rssi')) {
      context.handle(_lastRssiMeta,
          lastRssi.isAcceptableOrUnknown(data['last_rssi']!, _lastRssiMeta));
    }
    if (data.containsKey('battery_pct')) {
      context.handle(
          _batteryPctMeta,
          batteryPct.isAcceptableOrUnknown(
              data['battery_pct']!, _batteryPctMeta));
    }
    if (data.containsKey('dl_heard')) {
      context.handle(_dlHeardMeta,
          dlHeard.isAcceptableOrUnknown(data['dl_heard']!, _dlHeardMeta));
    }
    if (data.containsKey('first_seen_at')) {
      context.handle(
          _firstSeenAtMeta,
          firstSeenAt.isAcceptableOrUnknown(
              data['first_seen_at']!, _firstSeenAtMeta));
    } else if (isInserting) {
      context.missing(_firstSeenAtMeta);
    }
    if (data.containsKey('last_seen_at')) {
      context.handle(
          _lastSeenAtMeta,
          lastSeenAt.isAcceptableOrUnknown(
              data['last_seen_at']!, _lastSeenAtMeta));
    } else if (isInserting) {
      context.missing(_lastSeenAtMeta);
    }
    if (data.containsKey('last_heartbeat_at')) {
      context.handle(
          _lastHeartbeatAtMeta,
          lastHeartbeatAt.isAcceptableOrUnknown(
              data['last_heartbeat_at']!, _lastHeartbeatAtMeta));
    }
    if (data.containsKey('last_boot_ctr')) {
      context.handle(
          _lastBootCtrMeta,
          lastBootCtr.isAcceptableOrUnknown(
              data['last_boot_ctr']!, _lastBootCtrMeta));
    }
    if (data.containsKey('last_msg_ctr')) {
      context.handle(
          _lastMsgCtrMeta,
          lastMsgCtr.isAcceptableOrUnknown(
              data['last_msg_ctr']!, _lastMsgCtrMeta));
    }
    if (data.containsKey('supervision_state')) {
      context.handle(
          _supervisionStateMeta,
          supervisionState.isAcceptableOrUnknown(
              data['supervision_state']!, _supervisionStateMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    }
    if (data.containsKey('zone_id')) {
      context.handle(_zoneIdMeta,
          zoneId.isAcceptableOrUnknown(data['zone_id']!, _zoneIdMeta));
    }
    if (data.containsKey('address_id')) {
      context.handle(_addressIdMeta,
          addressId.isAcceptableOrUnknown(data['address_id']!, _addressIdMeta));
    }
    if (data.containsKey('link_kind')) {
      context.handle(_linkKindMeta,
          linkKind.isAcceptableOrUnknown(data['link_kind']!, _linkKindMeta));
    }
    if (data.containsKey('registry_state')) {
      context.handle(
          _registryStateMeta,
          registryState.isAcceptableOrUnknown(
              data['registry_state']!, _registryStateMeta));
    }
    if (data.containsKey('last_dev_seq')) {
      context.handle(
          _lastDevSeqMeta,
          lastDevSeq.isAcceptableOrUnknown(
              data['last_dev_seq']!, _lastDevSeqMeta));
    }
    if (data.containsKey('alarm_latched')) {
      context.handle(
          _alarmLatchedMeta,
          alarmLatched.isAcceptableOrUnknown(
              data['alarm_latched']!, _alarmLatchedMeta));
    }
    if (data.containsKey('alarm_latched_at')) {
      context.handle(
          _alarmLatchedAtMeta,
          alarmLatchedAt.isAcceptableOrUnknown(
              data['alarm_latched_at']!, _alarmLatchedAtMeta));
    }
    if (data.containsKey('alarm_code')) {
      context.handle(_alarmCodeMeta,
          alarmCode.isAcceptableOrUnknown(data['alarm_code']!, _alarmCodeMeta));
    }
    if (data.containsKey('alarm_temp_tenths')) {
      context.handle(
          _alarmTempTenthsMeta,
          alarmTempTenths.isAcceptableOrUnknown(
              data['alarm_temp_tenths']!, _alarmTempTenthsMeta));
    }
    if (data.containsKey('sensor_wet')) {
      context.handle(_sensorWetMeta,
          sensorWet.isAcceptableOrUnknown(data['sensor_wet']!, _sensorWetMeta));
    }
    if (data.containsKey('caps')) {
      context.handle(
          _capsMeta, caps.isAcceptableOrUnknown(data['caps']!, _capsMeta));
    }
    if (data.containsKey('limit_warnings')) {
      context.handle(
          _limitWarningsMeta,
          limitWarnings.isAcceptableOrUnknown(
              data['limit_warnings']!, _limitWarningsMeta));
    }
    if (data.containsKey('sounder_mode')) {
      context.handle(
          _sounderModeMeta,
          sounderMode.isAcceptableOrUnknown(
              data['sounder_mode']!, _sounderModeMeta));
    }
    if (data.containsKey('board_state')) {
      context.handle(
          _boardStateMeta,
          boardState.isAcceptableOrUnknown(
              data['board_state']!, _boardStateMeta));
    }
    if (data.containsKey('board_flags')) {
      context.handle(
          _boardFlagsMeta,
          boardFlags.isAcceptableOrUnknown(
              data['board_flags']!, _boardFlagsMeta));
    }
    if (data.containsKey('table_synced_at')) {
      context.handle(
          _tableSyncedAtMeta,
          tableSyncedAt.isAcceptableOrUnknown(
              data['table_synced_at']!, _tableSyncedAtMeta));
    }
    if (data.containsKey('parent_candidates')) {
      context.handle(
          _parentCandidatesMeta,
          parentCandidates.isAcceptableOrUnknown(
              data['parent_candidates']!, _parentCandidatesMeta));
    }
    if (data.containsKey('product_code')) {
      context.handle(
          _productCodeMeta,
          productCode.isAcceptableOrUnknown(
              data['product_code']!, _productCodeMeta));
    }
    if (data.containsKey('hw_rev')) {
      context.handle(
          _hwRevMeta, hwRev.isAcceptableOrUnknown(data['hw_rev']!, _hwRevMeta));
    }
    if (data.containsKey('fw_version')) {
      context.handle(_fwVersionMeta,
          fwVersion.isAcceptableOrUnknown(data['fw_version']!, _fwVersionMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {mac};
  @override
  MeshDevice map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MeshDevice(
      mac: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}mac'])!,
      role: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}role'])!,
      layer: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}layer'])!,
      parentMac: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}parent_mac']),
      lastRssi: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_rssi']),
      batteryPct: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}battery_pct']),
      dlHeard: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}dl_heard']),
      firstSeenAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}first_seen_at'])!,
      lastSeenAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}last_seen_at'])!,
      lastHeartbeatAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_heartbeat_at']),
      lastBootCtr: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_boot_ctr'])!,
      lastMsgCtr: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_msg_ctr'])!,
      supervisionState: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}supervision_state'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name']),
      zoneId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}zone_id']),
      addressId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}address_id']),
      linkKind: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}link_kind'])!,
      registryState: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}registry_state']),
      lastDevSeq: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_dev_seq'])!,
      alarmLatched: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}alarm_latched'])!,
      alarmLatchedAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}alarm_latched_at']),
      alarmCode: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}alarm_code']),
      alarmTempTenths: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}alarm_temp_tenths']),
      sensorWet: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}sensor_wet'])!,
      caps: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}caps']),
      limitWarnings: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}limit_warnings'])!,
      sounderMode: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}sounder_mode']),
      boardState: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}board_state']),
      boardFlags: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}board_flags'])!,
      tableSyncedAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}table_synced_at']),
      parentCandidates: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}parent_candidates']),
      productCode: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}product_code']),
      hwRev: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}hw_rev']),
      fwVersion: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}fw_version']),
    );
  }

  @override
  $MeshDevicesTable createAlias(String alias) {
    return $MeshDevicesTable(attachedDatabase, alias);
  }
}

class MeshDevice extends DataClass implements Insertable<MeshDevice> {
  final String mac;
  final int role;
  final int layer;
  final String? parentMac;
  final int? lastRssi;
  final int? batteryPct;
  final int? dlHeard;
  final DateTime firstSeenAt;
  final DateTime lastSeenAt;
  final DateTime? lastHeartbeatAt;
  final int lastBootCtr;
  final int lastMsgCtr;
  final int supervisionState;
  final String? name;
  final int? zoneId;
  final int? addressId;
  final int linkKind;
  final String? registryState;
  final int lastDevSeq;
  final int alarmLatched;
  final DateTime? alarmLatchedAt;
  final int? alarmCode;
  final int? alarmTempTenths;
  final int sensorWet;
  final int? caps;
  final int limitWarnings;
  final int? sounderMode;
  final int? boardState;
  final int boardFlags;
  final DateTime? tableSyncedAt;
  final String? parentCandidates;
  final int? productCode;
  final int? hwRev;
  final String? fwVersion;
  const MeshDevice(
      {required this.mac,
      required this.role,
      required this.layer,
      this.parentMac,
      this.lastRssi,
      this.batteryPct,
      this.dlHeard,
      required this.firstSeenAt,
      required this.lastSeenAt,
      this.lastHeartbeatAt,
      required this.lastBootCtr,
      required this.lastMsgCtr,
      required this.supervisionState,
      this.name,
      this.zoneId,
      this.addressId,
      required this.linkKind,
      this.registryState,
      required this.lastDevSeq,
      required this.alarmLatched,
      this.alarmLatchedAt,
      this.alarmCode,
      this.alarmTempTenths,
      required this.sensorWet,
      this.caps,
      required this.limitWarnings,
      this.sounderMode,
      this.boardState,
      required this.boardFlags,
      this.tableSyncedAt,
      this.parentCandidates,
      this.productCode,
      this.hwRev,
      this.fwVersion});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['mac'] = Variable<String>(mac);
    map['role'] = Variable<int>(role);
    map['layer'] = Variable<int>(layer);
    if (!nullToAbsent || parentMac != null) {
      map['parent_mac'] = Variable<String>(parentMac);
    }
    if (!nullToAbsent || lastRssi != null) {
      map['last_rssi'] = Variable<int>(lastRssi);
    }
    if (!nullToAbsent || batteryPct != null) {
      map['battery_pct'] = Variable<int>(batteryPct);
    }
    if (!nullToAbsent || dlHeard != null) {
      map['dl_heard'] = Variable<int>(dlHeard);
    }
    map['first_seen_at'] = Variable<DateTime>(firstSeenAt);
    map['last_seen_at'] = Variable<DateTime>(lastSeenAt);
    if (!nullToAbsent || lastHeartbeatAt != null) {
      map['last_heartbeat_at'] = Variable<DateTime>(lastHeartbeatAt);
    }
    map['last_boot_ctr'] = Variable<int>(lastBootCtr);
    map['last_msg_ctr'] = Variable<int>(lastMsgCtr);
    map['supervision_state'] = Variable<int>(supervisionState);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    if (!nullToAbsent || zoneId != null) {
      map['zone_id'] = Variable<int>(zoneId);
    }
    if (!nullToAbsent || addressId != null) {
      map['address_id'] = Variable<int>(addressId);
    }
    map['link_kind'] = Variable<int>(linkKind);
    if (!nullToAbsent || registryState != null) {
      map['registry_state'] = Variable<String>(registryState);
    }
    map['last_dev_seq'] = Variable<int>(lastDevSeq);
    map['alarm_latched'] = Variable<int>(alarmLatched);
    if (!nullToAbsent || alarmLatchedAt != null) {
      map['alarm_latched_at'] = Variable<DateTime>(alarmLatchedAt);
    }
    if (!nullToAbsent || alarmCode != null) {
      map['alarm_code'] = Variable<int>(alarmCode);
    }
    if (!nullToAbsent || alarmTempTenths != null) {
      map['alarm_temp_tenths'] = Variable<int>(alarmTempTenths);
    }
    map['sensor_wet'] = Variable<int>(sensorWet);
    if (!nullToAbsent || caps != null) {
      map['caps'] = Variable<int>(caps);
    }
    map['limit_warnings'] = Variable<int>(limitWarnings);
    if (!nullToAbsent || sounderMode != null) {
      map['sounder_mode'] = Variable<int>(sounderMode);
    }
    if (!nullToAbsent || boardState != null) {
      map['board_state'] = Variable<int>(boardState);
    }
    map['board_flags'] = Variable<int>(boardFlags);
    if (!nullToAbsent || tableSyncedAt != null) {
      map['table_synced_at'] = Variable<DateTime>(tableSyncedAt);
    }
    if (!nullToAbsent || parentCandidates != null) {
      map['parent_candidates'] = Variable<String>(parentCandidates);
    }
    if (!nullToAbsent || productCode != null) {
      map['product_code'] = Variable<int>(productCode);
    }
    if (!nullToAbsent || hwRev != null) {
      map['hw_rev'] = Variable<int>(hwRev);
    }
    if (!nullToAbsent || fwVersion != null) {
      map['fw_version'] = Variable<String>(fwVersion);
    }
    return map;
  }

  MeshDevicesCompanion toCompanion(bool nullToAbsent) {
    return MeshDevicesCompanion(
      mac: Value(mac),
      role: Value(role),
      layer: Value(layer),
      parentMac: parentMac == null && nullToAbsent
          ? const Value.absent()
          : Value(parentMac),
      lastRssi: lastRssi == null && nullToAbsent
          ? const Value.absent()
          : Value(lastRssi),
      batteryPct: batteryPct == null && nullToAbsent
          ? const Value.absent()
          : Value(batteryPct),
      dlHeard: dlHeard == null && nullToAbsent
          ? const Value.absent()
          : Value(dlHeard),
      firstSeenAt: Value(firstSeenAt),
      lastSeenAt: Value(lastSeenAt),
      lastHeartbeatAt: lastHeartbeatAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastHeartbeatAt),
      lastBootCtr: Value(lastBootCtr),
      lastMsgCtr: Value(lastMsgCtr),
      supervisionState: Value(supervisionState),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      zoneId:
          zoneId == null && nullToAbsent ? const Value.absent() : Value(zoneId),
      addressId: addressId == null && nullToAbsent
          ? const Value.absent()
          : Value(addressId),
      linkKind: Value(linkKind),
      registryState: registryState == null && nullToAbsent
          ? const Value.absent()
          : Value(registryState),
      lastDevSeq: Value(lastDevSeq),
      alarmLatched: Value(alarmLatched),
      alarmLatchedAt: alarmLatchedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(alarmLatchedAt),
      alarmCode: alarmCode == null && nullToAbsent
          ? const Value.absent()
          : Value(alarmCode),
      alarmTempTenths: alarmTempTenths == null && nullToAbsent
          ? const Value.absent()
          : Value(alarmTempTenths),
      sensorWet: Value(sensorWet),
      caps: caps == null && nullToAbsent ? const Value.absent() : Value(caps),
      limitWarnings: Value(limitWarnings),
      sounderMode: sounderMode == null && nullToAbsent
          ? const Value.absent()
          : Value(sounderMode),
      boardState: boardState == null && nullToAbsent
          ? const Value.absent()
          : Value(boardState),
      boardFlags: Value(boardFlags),
      tableSyncedAt: tableSyncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(tableSyncedAt),
      parentCandidates: parentCandidates == null && nullToAbsent
          ? const Value.absent()
          : Value(parentCandidates),
      productCode: productCode == null && nullToAbsent
          ? const Value.absent()
          : Value(productCode),
      hwRev:
          hwRev == null && nullToAbsent ? const Value.absent() : Value(hwRev),
      fwVersion: fwVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(fwVersion),
    );
  }

  factory MeshDevice.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MeshDevice(
      mac: serializer.fromJson<String>(json['mac']),
      role: serializer.fromJson<int>(json['role']),
      layer: serializer.fromJson<int>(json['layer']),
      parentMac: serializer.fromJson<String?>(json['parentMac']),
      lastRssi: serializer.fromJson<int?>(json['lastRssi']),
      batteryPct: serializer.fromJson<int?>(json['batteryPct']),
      dlHeard: serializer.fromJson<int?>(json['dlHeard']),
      firstSeenAt: serializer.fromJson<DateTime>(json['firstSeenAt']),
      lastSeenAt: serializer.fromJson<DateTime>(json['lastSeenAt']),
      lastHeartbeatAt: serializer.fromJson<DateTime?>(json['lastHeartbeatAt']),
      lastBootCtr: serializer.fromJson<int>(json['lastBootCtr']),
      lastMsgCtr: serializer.fromJson<int>(json['lastMsgCtr']),
      supervisionState: serializer.fromJson<int>(json['supervisionState']),
      name: serializer.fromJson<String?>(json['name']),
      zoneId: serializer.fromJson<int?>(json['zoneId']),
      addressId: serializer.fromJson<int?>(json['addressId']),
      linkKind: serializer.fromJson<int>(json['linkKind']),
      registryState: serializer.fromJson<String?>(json['registryState']),
      lastDevSeq: serializer.fromJson<int>(json['lastDevSeq']),
      alarmLatched: serializer.fromJson<int>(json['alarmLatched']),
      alarmLatchedAt: serializer.fromJson<DateTime?>(json['alarmLatchedAt']),
      alarmCode: serializer.fromJson<int?>(json['alarmCode']),
      alarmTempTenths: serializer.fromJson<int?>(json['alarmTempTenths']),
      sensorWet: serializer.fromJson<int>(json['sensorWet']),
      caps: serializer.fromJson<int?>(json['caps']),
      limitWarnings: serializer.fromJson<int>(json['limitWarnings']),
      sounderMode: serializer.fromJson<int?>(json['sounderMode']),
      boardState: serializer.fromJson<int?>(json['boardState']),
      boardFlags: serializer.fromJson<int>(json['boardFlags']),
      tableSyncedAt: serializer.fromJson<DateTime?>(json['tableSyncedAt']),
      parentCandidates: serializer.fromJson<String?>(json['parentCandidates']),
      productCode: serializer.fromJson<int?>(json['productCode']),
      hwRev: serializer.fromJson<int?>(json['hwRev']),
      fwVersion: serializer.fromJson<String?>(json['fwVersion']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'mac': serializer.toJson<String>(mac),
      'role': serializer.toJson<int>(role),
      'layer': serializer.toJson<int>(layer),
      'parentMac': serializer.toJson<String?>(parentMac),
      'lastRssi': serializer.toJson<int?>(lastRssi),
      'batteryPct': serializer.toJson<int?>(batteryPct),
      'dlHeard': serializer.toJson<int?>(dlHeard),
      'firstSeenAt': serializer.toJson<DateTime>(firstSeenAt),
      'lastSeenAt': serializer.toJson<DateTime>(lastSeenAt),
      'lastHeartbeatAt': serializer.toJson<DateTime?>(lastHeartbeatAt),
      'lastBootCtr': serializer.toJson<int>(lastBootCtr),
      'lastMsgCtr': serializer.toJson<int>(lastMsgCtr),
      'supervisionState': serializer.toJson<int>(supervisionState),
      'name': serializer.toJson<String?>(name),
      'zoneId': serializer.toJson<int?>(zoneId),
      'addressId': serializer.toJson<int?>(addressId),
      'linkKind': serializer.toJson<int>(linkKind),
      'registryState': serializer.toJson<String?>(registryState),
      'lastDevSeq': serializer.toJson<int>(lastDevSeq),
      'alarmLatched': serializer.toJson<int>(alarmLatched),
      'alarmLatchedAt': serializer.toJson<DateTime?>(alarmLatchedAt),
      'alarmCode': serializer.toJson<int?>(alarmCode),
      'alarmTempTenths': serializer.toJson<int?>(alarmTempTenths),
      'sensorWet': serializer.toJson<int>(sensorWet),
      'caps': serializer.toJson<int?>(caps),
      'limitWarnings': serializer.toJson<int>(limitWarnings),
      'sounderMode': serializer.toJson<int?>(sounderMode),
      'boardState': serializer.toJson<int?>(boardState),
      'boardFlags': serializer.toJson<int>(boardFlags),
      'tableSyncedAt': serializer.toJson<DateTime?>(tableSyncedAt),
      'parentCandidates': serializer.toJson<String?>(parentCandidates),
      'productCode': serializer.toJson<int?>(productCode),
      'hwRev': serializer.toJson<int?>(hwRev),
      'fwVersion': serializer.toJson<String?>(fwVersion),
    };
  }

  MeshDevice copyWith(
          {String? mac,
          int? role,
          int? layer,
          Value<String?> parentMac = const Value.absent(),
          Value<int?> lastRssi = const Value.absent(),
          Value<int?> batteryPct = const Value.absent(),
          Value<int?> dlHeard = const Value.absent(),
          DateTime? firstSeenAt,
          DateTime? lastSeenAt,
          Value<DateTime?> lastHeartbeatAt = const Value.absent(),
          int? lastBootCtr,
          int? lastMsgCtr,
          int? supervisionState,
          Value<String?> name = const Value.absent(),
          Value<int?> zoneId = const Value.absent(),
          Value<int?> addressId = const Value.absent(),
          int? linkKind,
          Value<String?> registryState = const Value.absent(),
          int? lastDevSeq,
          int? alarmLatched,
          Value<DateTime?> alarmLatchedAt = const Value.absent(),
          Value<int?> alarmCode = const Value.absent(),
          Value<int?> alarmTempTenths = const Value.absent(),
          int? sensorWet,
          Value<int?> caps = const Value.absent(),
          int? limitWarnings,
          Value<int?> sounderMode = const Value.absent(),
          Value<int?> boardState = const Value.absent(),
          int? boardFlags,
          Value<DateTime?> tableSyncedAt = const Value.absent(),
          Value<String?> parentCandidates = const Value.absent(),
          Value<int?> productCode = const Value.absent(),
          Value<int?> hwRev = const Value.absent(),
          Value<String?> fwVersion = const Value.absent()}) =>
      MeshDevice(
        mac: mac ?? this.mac,
        role: role ?? this.role,
        layer: layer ?? this.layer,
        parentMac: parentMac.present ? parentMac.value : this.parentMac,
        lastRssi: lastRssi.present ? lastRssi.value : this.lastRssi,
        batteryPct: batteryPct.present ? batteryPct.value : this.batteryPct,
        dlHeard: dlHeard.present ? dlHeard.value : this.dlHeard,
        firstSeenAt: firstSeenAt ?? this.firstSeenAt,
        lastSeenAt: lastSeenAt ?? this.lastSeenAt,
        lastHeartbeatAt: lastHeartbeatAt.present
            ? lastHeartbeatAt.value
            : this.lastHeartbeatAt,
        lastBootCtr: lastBootCtr ?? this.lastBootCtr,
        lastMsgCtr: lastMsgCtr ?? this.lastMsgCtr,
        supervisionState: supervisionState ?? this.supervisionState,
        name: name.present ? name.value : this.name,
        zoneId: zoneId.present ? zoneId.value : this.zoneId,
        addressId: addressId.present ? addressId.value : this.addressId,
        linkKind: linkKind ?? this.linkKind,
        registryState:
            registryState.present ? registryState.value : this.registryState,
        lastDevSeq: lastDevSeq ?? this.lastDevSeq,
        alarmLatched: alarmLatched ?? this.alarmLatched,
        alarmLatchedAt:
            alarmLatchedAt.present ? alarmLatchedAt.value : this.alarmLatchedAt,
        alarmCode: alarmCode.present ? alarmCode.value : this.alarmCode,
        alarmTempTenths: alarmTempTenths.present
            ? alarmTempTenths.value
            : this.alarmTempTenths,
        sensorWet: sensorWet ?? this.sensorWet,
        caps: caps.present ? caps.value : this.caps,
        limitWarnings: limitWarnings ?? this.limitWarnings,
        sounderMode: sounderMode.present ? sounderMode.value : this.sounderMode,
        boardState: boardState.present ? boardState.value : this.boardState,
        boardFlags: boardFlags ?? this.boardFlags,
        tableSyncedAt:
            tableSyncedAt.present ? tableSyncedAt.value : this.tableSyncedAt,
        parentCandidates: parentCandidates.present
            ? parentCandidates.value
            : this.parentCandidates,
        productCode: productCode.present ? productCode.value : this.productCode,
        hwRev: hwRev.present ? hwRev.value : this.hwRev,
        fwVersion: fwVersion.present ? fwVersion.value : this.fwVersion,
      );
  MeshDevice copyWithCompanion(MeshDevicesCompanion data) {
    return MeshDevice(
      mac: data.mac.present ? data.mac.value : this.mac,
      role: data.role.present ? data.role.value : this.role,
      layer: data.layer.present ? data.layer.value : this.layer,
      parentMac: data.parentMac.present ? data.parentMac.value : this.parentMac,
      lastRssi: data.lastRssi.present ? data.lastRssi.value : this.lastRssi,
      batteryPct:
          data.batteryPct.present ? data.batteryPct.value : this.batteryPct,
      dlHeard: data.dlHeard.present ? data.dlHeard.value : this.dlHeard,
      firstSeenAt:
          data.firstSeenAt.present ? data.firstSeenAt.value : this.firstSeenAt,
      lastSeenAt:
          data.lastSeenAt.present ? data.lastSeenAt.value : this.lastSeenAt,
      lastHeartbeatAt: data.lastHeartbeatAt.present
          ? data.lastHeartbeatAt.value
          : this.lastHeartbeatAt,
      lastBootCtr:
          data.lastBootCtr.present ? data.lastBootCtr.value : this.lastBootCtr,
      lastMsgCtr:
          data.lastMsgCtr.present ? data.lastMsgCtr.value : this.lastMsgCtr,
      supervisionState: data.supervisionState.present
          ? data.supervisionState.value
          : this.supervisionState,
      name: data.name.present ? data.name.value : this.name,
      zoneId: data.zoneId.present ? data.zoneId.value : this.zoneId,
      addressId: data.addressId.present ? data.addressId.value : this.addressId,
      linkKind: data.linkKind.present ? data.linkKind.value : this.linkKind,
      registryState: data.registryState.present
          ? data.registryState.value
          : this.registryState,
      lastDevSeq:
          data.lastDevSeq.present ? data.lastDevSeq.value : this.lastDevSeq,
      alarmLatched: data.alarmLatched.present
          ? data.alarmLatched.value
          : this.alarmLatched,
      alarmLatchedAt: data.alarmLatchedAt.present
          ? data.alarmLatchedAt.value
          : this.alarmLatchedAt,
      alarmCode: data.alarmCode.present ? data.alarmCode.value : this.alarmCode,
      alarmTempTenths: data.alarmTempTenths.present
          ? data.alarmTempTenths.value
          : this.alarmTempTenths,
      sensorWet: data.sensorWet.present ? data.sensorWet.value : this.sensorWet,
      caps: data.caps.present ? data.caps.value : this.caps,
      limitWarnings: data.limitWarnings.present
          ? data.limitWarnings.value
          : this.limitWarnings,
      sounderMode:
          data.sounderMode.present ? data.sounderMode.value : this.sounderMode,
      boardState:
          data.boardState.present ? data.boardState.value : this.boardState,
      boardFlags:
          data.boardFlags.present ? data.boardFlags.value : this.boardFlags,
      tableSyncedAt: data.tableSyncedAt.present
          ? data.tableSyncedAt.value
          : this.tableSyncedAt,
      parentCandidates: data.parentCandidates.present
          ? data.parentCandidates.value
          : this.parentCandidates,
      productCode:
          data.productCode.present ? data.productCode.value : this.productCode,
      hwRev: data.hwRev.present ? data.hwRev.value : this.hwRev,
      fwVersion: data.fwVersion.present ? data.fwVersion.value : this.fwVersion,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MeshDevice(')
          ..write('mac: $mac, ')
          ..write('role: $role, ')
          ..write('layer: $layer, ')
          ..write('parentMac: $parentMac, ')
          ..write('lastRssi: $lastRssi, ')
          ..write('batteryPct: $batteryPct, ')
          ..write('dlHeard: $dlHeard, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('lastHeartbeatAt: $lastHeartbeatAt, ')
          ..write('lastBootCtr: $lastBootCtr, ')
          ..write('lastMsgCtr: $lastMsgCtr, ')
          ..write('supervisionState: $supervisionState, ')
          ..write('name: $name, ')
          ..write('zoneId: $zoneId, ')
          ..write('addressId: $addressId, ')
          ..write('linkKind: $linkKind, ')
          ..write('registryState: $registryState, ')
          ..write('lastDevSeq: $lastDevSeq, ')
          ..write('alarmLatched: $alarmLatched, ')
          ..write('alarmLatchedAt: $alarmLatchedAt, ')
          ..write('alarmCode: $alarmCode, ')
          ..write('alarmTempTenths: $alarmTempTenths, ')
          ..write('sensorWet: $sensorWet, ')
          ..write('caps: $caps, ')
          ..write('limitWarnings: $limitWarnings, ')
          ..write('sounderMode: $sounderMode, ')
          ..write('boardState: $boardState, ')
          ..write('boardFlags: $boardFlags, ')
          ..write('tableSyncedAt: $tableSyncedAt, ')
          ..write('parentCandidates: $parentCandidates, ')
          ..write('productCode: $productCode, ')
          ..write('hwRev: $hwRev, ')
          ..write('fwVersion: $fwVersion')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
        mac,
        role,
        layer,
        parentMac,
        lastRssi,
        batteryPct,
        dlHeard,
        firstSeenAt,
        lastSeenAt,
        lastHeartbeatAt,
        lastBootCtr,
        lastMsgCtr,
        supervisionState,
        name,
        zoneId,
        addressId,
        linkKind,
        registryState,
        lastDevSeq,
        alarmLatched,
        alarmLatchedAt,
        alarmCode,
        alarmTempTenths,
        sensorWet,
        caps,
        limitWarnings,
        sounderMode,
        boardState,
        boardFlags,
        tableSyncedAt,
        parentCandidates,
        productCode,
        hwRev,
        fwVersion
      ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MeshDevice &&
          other.mac == this.mac &&
          other.role == this.role &&
          other.layer == this.layer &&
          other.parentMac == this.parentMac &&
          other.lastRssi == this.lastRssi &&
          other.batteryPct == this.batteryPct &&
          other.dlHeard == this.dlHeard &&
          other.firstSeenAt == this.firstSeenAt &&
          other.lastSeenAt == this.lastSeenAt &&
          other.lastHeartbeatAt == this.lastHeartbeatAt &&
          other.lastBootCtr == this.lastBootCtr &&
          other.lastMsgCtr == this.lastMsgCtr &&
          other.supervisionState == this.supervisionState &&
          other.name == this.name &&
          other.zoneId == this.zoneId &&
          other.addressId == this.addressId &&
          other.linkKind == this.linkKind &&
          other.registryState == this.registryState &&
          other.lastDevSeq == this.lastDevSeq &&
          other.alarmLatched == this.alarmLatched &&
          other.alarmLatchedAt == this.alarmLatchedAt &&
          other.alarmCode == this.alarmCode &&
          other.alarmTempTenths == this.alarmTempTenths &&
          other.sensorWet == this.sensorWet &&
          other.caps == this.caps &&
          other.limitWarnings == this.limitWarnings &&
          other.sounderMode == this.sounderMode &&
          other.boardState == this.boardState &&
          other.boardFlags == this.boardFlags &&
          other.tableSyncedAt == this.tableSyncedAt &&
          other.parentCandidates == this.parentCandidates &&
          other.productCode == this.productCode &&
          other.hwRev == this.hwRev &&
          other.fwVersion == this.fwVersion);
}

class MeshDevicesCompanion extends UpdateCompanion<MeshDevice> {
  final Value<String> mac;
  final Value<int> role;
  final Value<int> layer;
  final Value<String?> parentMac;
  final Value<int?> lastRssi;
  final Value<int?> batteryPct;
  final Value<int?> dlHeard;
  final Value<DateTime> firstSeenAt;
  final Value<DateTime> lastSeenAt;
  final Value<DateTime?> lastHeartbeatAt;
  final Value<int> lastBootCtr;
  final Value<int> lastMsgCtr;
  final Value<int> supervisionState;
  final Value<String?> name;
  final Value<int?> zoneId;
  final Value<int?> addressId;
  final Value<int> linkKind;
  final Value<String?> registryState;
  final Value<int> lastDevSeq;
  final Value<int> alarmLatched;
  final Value<DateTime?> alarmLatchedAt;
  final Value<int?> alarmCode;
  final Value<int?> alarmTempTenths;
  final Value<int> sensorWet;
  final Value<int?> caps;
  final Value<int> limitWarnings;
  final Value<int?> sounderMode;
  final Value<int?> boardState;
  final Value<int> boardFlags;
  final Value<DateTime?> tableSyncedAt;
  final Value<String?> parentCandidates;
  final Value<int?> productCode;
  final Value<int?> hwRev;
  final Value<String?> fwVersion;
  final Value<int> rowid;
  const MeshDevicesCompanion({
    this.mac = const Value.absent(),
    this.role = const Value.absent(),
    this.layer = const Value.absent(),
    this.parentMac = const Value.absent(),
    this.lastRssi = const Value.absent(),
    this.batteryPct = const Value.absent(),
    this.dlHeard = const Value.absent(),
    this.firstSeenAt = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
    this.lastHeartbeatAt = const Value.absent(),
    this.lastBootCtr = const Value.absent(),
    this.lastMsgCtr = const Value.absent(),
    this.supervisionState = const Value.absent(),
    this.name = const Value.absent(),
    this.zoneId = const Value.absent(),
    this.addressId = const Value.absent(),
    this.linkKind = const Value.absent(),
    this.registryState = const Value.absent(),
    this.lastDevSeq = const Value.absent(),
    this.alarmLatched = const Value.absent(),
    this.alarmLatchedAt = const Value.absent(),
    this.alarmCode = const Value.absent(),
    this.alarmTempTenths = const Value.absent(),
    this.sensorWet = const Value.absent(),
    this.caps = const Value.absent(),
    this.limitWarnings = const Value.absent(),
    this.sounderMode = const Value.absent(),
    this.boardState = const Value.absent(),
    this.boardFlags = const Value.absent(),
    this.tableSyncedAt = const Value.absent(),
    this.parentCandidates = const Value.absent(),
    this.productCode = const Value.absent(),
    this.hwRev = const Value.absent(),
    this.fwVersion = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MeshDevicesCompanion.insert({
    required String mac,
    this.role = const Value.absent(),
    this.layer = const Value.absent(),
    this.parentMac = const Value.absent(),
    this.lastRssi = const Value.absent(),
    this.batteryPct = const Value.absent(),
    this.dlHeard = const Value.absent(),
    required DateTime firstSeenAt,
    required DateTime lastSeenAt,
    this.lastHeartbeatAt = const Value.absent(),
    this.lastBootCtr = const Value.absent(),
    this.lastMsgCtr = const Value.absent(),
    this.supervisionState = const Value.absent(),
    this.name = const Value.absent(),
    this.zoneId = const Value.absent(),
    this.addressId = const Value.absent(),
    this.linkKind = const Value.absent(),
    this.registryState = const Value.absent(),
    this.lastDevSeq = const Value.absent(),
    this.alarmLatched = const Value.absent(),
    this.alarmLatchedAt = const Value.absent(),
    this.alarmCode = const Value.absent(),
    this.alarmTempTenths = const Value.absent(),
    this.sensorWet = const Value.absent(),
    this.caps = const Value.absent(),
    this.limitWarnings = const Value.absent(),
    this.sounderMode = const Value.absent(),
    this.boardState = const Value.absent(),
    this.boardFlags = const Value.absent(),
    this.tableSyncedAt = const Value.absent(),
    this.parentCandidates = const Value.absent(),
    this.productCode = const Value.absent(),
    this.hwRev = const Value.absent(),
    this.fwVersion = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : mac = Value(mac),
        firstSeenAt = Value(firstSeenAt),
        lastSeenAt = Value(lastSeenAt);
  static Insertable<MeshDevice> custom({
    Expression<String>? mac,
    Expression<int>? role,
    Expression<int>? layer,
    Expression<String>? parentMac,
    Expression<int>? lastRssi,
    Expression<int>? batteryPct,
    Expression<int>? dlHeard,
    Expression<DateTime>? firstSeenAt,
    Expression<DateTime>? lastSeenAt,
    Expression<DateTime>? lastHeartbeatAt,
    Expression<int>? lastBootCtr,
    Expression<int>? lastMsgCtr,
    Expression<int>? supervisionState,
    Expression<String>? name,
    Expression<int>? zoneId,
    Expression<int>? addressId,
    Expression<int>? linkKind,
    Expression<String>? registryState,
    Expression<int>? lastDevSeq,
    Expression<int>? alarmLatched,
    Expression<DateTime>? alarmLatchedAt,
    Expression<int>? alarmCode,
    Expression<int>? alarmTempTenths,
    Expression<int>? sensorWet,
    Expression<int>? caps,
    Expression<int>? limitWarnings,
    Expression<int>? sounderMode,
    Expression<int>? boardState,
    Expression<int>? boardFlags,
    Expression<DateTime>? tableSyncedAt,
    Expression<String>? parentCandidates,
    Expression<int>? productCode,
    Expression<int>? hwRev,
    Expression<String>? fwVersion,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (mac != null) 'mac': mac,
      if (role != null) 'role': role,
      if (layer != null) 'layer': layer,
      if (parentMac != null) 'parent_mac': parentMac,
      if (lastRssi != null) 'last_rssi': lastRssi,
      if (batteryPct != null) 'battery_pct': batteryPct,
      if (dlHeard != null) 'dl_heard': dlHeard,
      if (firstSeenAt != null) 'first_seen_at': firstSeenAt,
      if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
      if (lastHeartbeatAt != null) 'last_heartbeat_at': lastHeartbeatAt,
      if (lastBootCtr != null) 'last_boot_ctr': lastBootCtr,
      if (lastMsgCtr != null) 'last_msg_ctr': lastMsgCtr,
      if (supervisionState != null) 'supervision_state': supervisionState,
      if (name != null) 'name': name,
      if (zoneId != null) 'zone_id': zoneId,
      if (addressId != null) 'address_id': addressId,
      if (linkKind != null) 'link_kind': linkKind,
      if (registryState != null) 'registry_state': registryState,
      if (lastDevSeq != null) 'last_dev_seq': lastDevSeq,
      if (alarmLatched != null) 'alarm_latched': alarmLatched,
      if (alarmLatchedAt != null) 'alarm_latched_at': alarmLatchedAt,
      if (alarmCode != null) 'alarm_code': alarmCode,
      if (alarmTempTenths != null) 'alarm_temp_tenths': alarmTempTenths,
      if (sensorWet != null) 'sensor_wet': sensorWet,
      if (caps != null) 'caps': caps,
      if (limitWarnings != null) 'limit_warnings': limitWarnings,
      if (sounderMode != null) 'sounder_mode': sounderMode,
      if (boardState != null) 'board_state': boardState,
      if (boardFlags != null) 'board_flags': boardFlags,
      if (tableSyncedAt != null) 'table_synced_at': tableSyncedAt,
      if (parentCandidates != null) 'parent_candidates': parentCandidates,
      if (productCode != null) 'product_code': productCode,
      if (hwRev != null) 'hw_rev': hwRev,
      if (fwVersion != null) 'fw_version': fwVersion,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MeshDevicesCompanion copyWith(
      {Value<String>? mac,
      Value<int>? role,
      Value<int>? layer,
      Value<String?>? parentMac,
      Value<int?>? lastRssi,
      Value<int?>? batteryPct,
      Value<int?>? dlHeard,
      Value<DateTime>? firstSeenAt,
      Value<DateTime>? lastSeenAt,
      Value<DateTime?>? lastHeartbeatAt,
      Value<int>? lastBootCtr,
      Value<int>? lastMsgCtr,
      Value<int>? supervisionState,
      Value<String?>? name,
      Value<int?>? zoneId,
      Value<int?>? addressId,
      Value<int>? linkKind,
      Value<String?>? registryState,
      Value<int>? lastDevSeq,
      Value<int>? alarmLatched,
      Value<DateTime?>? alarmLatchedAt,
      Value<int?>? alarmCode,
      Value<int?>? alarmTempTenths,
      Value<int>? sensorWet,
      Value<int?>? caps,
      Value<int>? limitWarnings,
      Value<int?>? sounderMode,
      Value<int?>? boardState,
      Value<int>? boardFlags,
      Value<DateTime?>? tableSyncedAt,
      Value<String?>? parentCandidates,
      Value<int?>? productCode,
      Value<int?>? hwRev,
      Value<String?>? fwVersion,
      Value<int>? rowid}) {
    return MeshDevicesCompanion(
      mac: mac ?? this.mac,
      role: role ?? this.role,
      layer: layer ?? this.layer,
      parentMac: parentMac ?? this.parentMac,
      lastRssi: lastRssi ?? this.lastRssi,
      batteryPct: batteryPct ?? this.batteryPct,
      dlHeard: dlHeard ?? this.dlHeard,
      firstSeenAt: firstSeenAt ?? this.firstSeenAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      lastHeartbeatAt: lastHeartbeatAt ?? this.lastHeartbeatAt,
      lastBootCtr: lastBootCtr ?? this.lastBootCtr,
      lastMsgCtr: lastMsgCtr ?? this.lastMsgCtr,
      supervisionState: supervisionState ?? this.supervisionState,
      name: name ?? this.name,
      zoneId: zoneId ?? this.zoneId,
      addressId: addressId ?? this.addressId,
      linkKind: linkKind ?? this.linkKind,
      registryState: registryState ?? this.registryState,
      lastDevSeq: lastDevSeq ?? this.lastDevSeq,
      alarmLatched: alarmLatched ?? this.alarmLatched,
      alarmLatchedAt: alarmLatchedAt ?? this.alarmLatchedAt,
      alarmCode: alarmCode ?? this.alarmCode,
      alarmTempTenths: alarmTempTenths ?? this.alarmTempTenths,
      sensorWet: sensorWet ?? this.sensorWet,
      caps: caps ?? this.caps,
      limitWarnings: limitWarnings ?? this.limitWarnings,
      sounderMode: sounderMode ?? this.sounderMode,
      boardState: boardState ?? this.boardState,
      boardFlags: boardFlags ?? this.boardFlags,
      tableSyncedAt: tableSyncedAt ?? this.tableSyncedAt,
      parentCandidates: parentCandidates ?? this.parentCandidates,
      productCode: productCode ?? this.productCode,
      hwRev: hwRev ?? this.hwRev,
      fwVersion: fwVersion ?? this.fwVersion,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (mac.present) {
      map['mac'] = Variable<String>(mac.value);
    }
    if (role.present) {
      map['role'] = Variable<int>(role.value);
    }
    if (layer.present) {
      map['layer'] = Variable<int>(layer.value);
    }
    if (parentMac.present) {
      map['parent_mac'] = Variable<String>(parentMac.value);
    }
    if (lastRssi.present) {
      map['last_rssi'] = Variable<int>(lastRssi.value);
    }
    if (batteryPct.present) {
      map['battery_pct'] = Variable<int>(batteryPct.value);
    }
    if (dlHeard.present) {
      map['dl_heard'] = Variable<int>(dlHeard.value);
    }
    if (firstSeenAt.present) {
      map['first_seen_at'] = Variable<DateTime>(firstSeenAt.value);
    }
    if (lastSeenAt.present) {
      map['last_seen_at'] = Variable<DateTime>(lastSeenAt.value);
    }
    if (lastHeartbeatAt.present) {
      map['last_heartbeat_at'] = Variable<DateTime>(lastHeartbeatAt.value);
    }
    if (lastBootCtr.present) {
      map['last_boot_ctr'] = Variable<int>(lastBootCtr.value);
    }
    if (lastMsgCtr.present) {
      map['last_msg_ctr'] = Variable<int>(lastMsgCtr.value);
    }
    if (supervisionState.present) {
      map['supervision_state'] = Variable<int>(supervisionState.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (zoneId.present) {
      map['zone_id'] = Variable<int>(zoneId.value);
    }
    if (addressId.present) {
      map['address_id'] = Variable<int>(addressId.value);
    }
    if (linkKind.present) {
      map['link_kind'] = Variable<int>(linkKind.value);
    }
    if (registryState.present) {
      map['registry_state'] = Variable<String>(registryState.value);
    }
    if (lastDevSeq.present) {
      map['last_dev_seq'] = Variable<int>(lastDevSeq.value);
    }
    if (alarmLatched.present) {
      map['alarm_latched'] = Variable<int>(alarmLatched.value);
    }
    if (alarmLatchedAt.present) {
      map['alarm_latched_at'] = Variable<DateTime>(alarmLatchedAt.value);
    }
    if (alarmCode.present) {
      map['alarm_code'] = Variable<int>(alarmCode.value);
    }
    if (alarmTempTenths.present) {
      map['alarm_temp_tenths'] = Variable<int>(alarmTempTenths.value);
    }
    if (sensorWet.present) {
      map['sensor_wet'] = Variable<int>(sensorWet.value);
    }
    if (caps.present) {
      map['caps'] = Variable<int>(caps.value);
    }
    if (limitWarnings.present) {
      map['limit_warnings'] = Variable<int>(limitWarnings.value);
    }
    if (sounderMode.present) {
      map['sounder_mode'] = Variable<int>(sounderMode.value);
    }
    if (boardState.present) {
      map['board_state'] = Variable<int>(boardState.value);
    }
    if (boardFlags.present) {
      map['board_flags'] = Variable<int>(boardFlags.value);
    }
    if (tableSyncedAt.present) {
      map['table_synced_at'] = Variable<DateTime>(tableSyncedAt.value);
    }
    if (parentCandidates.present) {
      map['parent_candidates'] = Variable<String>(parentCandidates.value);
    }
    if (productCode.present) {
      map['product_code'] = Variable<int>(productCode.value);
    }
    if (hwRev.present) {
      map['hw_rev'] = Variable<int>(hwRev.value);
    }
    if (fwVersion.present) {
      map['fw_version'] = Variable<String>(fwVersion.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MeshDevicesCompanion(')
          ..write('mac: $mac, ')
          ..write('role: $role, ')
          ..write('layer: $layer, ')
          ..write('parentMac: $parentMac, ')
          ..write('lastRssi: $lastRssi, ')
          ..write('batteryPct: $batteryPct, ')
          ..write('dlHeard: $dlHeard, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('lastHeartbeatAt: $lastHeartbeatAt, ')
          ..write('lastBootCtr: $lastBootCtr, ')
          ..write('lastMsgCtr: $lastMsgCtr, ')
          ..write('supervisionState: $supervisionState, ')
          ..write('name: $name, ')
          ..write('zoneId: $zoneId, ')
          ..write('addressId: $addressId, ')
          ..write('linkKind: $linkKind, ')
          ..write('registryState: $registryState, ')
          ..write('lastDevSeq: $lastDevSeq, ')
          ..write('alarmLatched: $alarmLatched, ')
          ..write('alarmLatchedAt: $alarmLatchedAt, ')
          ..write('alarmCode: $alarmCode, ')
          ..write('alarmTempTenths: $alarmTempTenths, ')
          ..write('sensorWet: $sensorWet, ')
          ..write('caps: $caps, ')
          ..write('limitWarnings: $limitWarnings, ')
          ..write('sounderMode: $sounderMode, ')
          ..write('boardState: $boardState, ')
          ..write('boardFlags: $boardFlags, ')
          ..write('tableSyncedAt: $tableSyncedAt, ')
          ..write('parentCandidates: $parentCandidates, ')
          ..write('productCode: $productCode, ')
          ..write('hwRev: $hwRev, ')
          ..write('fwVersion: $fwVersion, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeviceEventsTable extends DeviceEvents
    with TableInfo<$DeviceEventsTable, DeviceEvent> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeviceEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _receivedAtMeta =
      const VerificationMeta('receivedAt');
  @override
  late final GeneratedColumn<DateTime> receivedAt = GeneratedColumn<DateTime>(
      'received_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _deviceMacMeta =
      const VerificationMeta('deviceMac');
  @override
  late final GeneratedColumn<String> deviceMac = GeneratedColumn<String>(
      'device_mac', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _msgTypeMeta =
      const VerificationMeta('msgType');
  @override
  late final GeneratedColumn<int> msgType = GeneratedColumn<int>(
      'msg_type', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _eventTypeMeta =
      const VerificationMeta('eventType');
  @override
  late final GeneratedColumn<int> eventType = GeneratedColumn<int>(
      'event_type', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _eventCodeMeta =
      const VerificationMeta('eventCode');
  @override
  late final GeneratedColumn<int> eventCode = GeneratedColumn<int>(
      'event_code', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _severityMeta =
      const VerificationMeta('severity');
  @override
  late final GeneratedColumn<int> severity = GeneratedColumn<int>(
      'severity', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _detailJsonMeta =
      const VerificationMeta('detailJson');
  @override
  late final GeneratedColumn<String> detailJson = GeneratedColumn<String>(
      'detail_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _packetIdMeta =
      const VerificationMeta('packetId');
  @override
  late final GeneratedColumn<int> packetId = GeneratedColumn<int>(
      'packet_id', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _errorKindMeta =
      const VerificationMeta('errorKind');
  @override
  late final GeneratedColumn<String> errorKind = GeneratedColumn<String>(
      'error_kind', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _ackedAtMeta =
      const VerificationMeta('ackedAt');
  @override
  late final GeneratedColumn<DateTime> ackedAt = GeneratedColumn<DateTime>(
      'acked_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _devSeqMeta = const VerificationMeta('devSeq');
  @override
  late final GeneratedColumn<int> devSeq = GeneratedColumn<int>(
      'dev_seq', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        receivedAt,
        deviceMac,
        msgType,
        eventType,
        eventCode,
        severity,
        detailJson,
        packetId,
        errorKind,
        ackedAt,
        devSeq
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'device_events';
  @override
  VerificationContext validateIntegrity(Insertable<DeviceEvent> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('received_at')) {
      context.handle(
          _receivedAtMeta,
          receivedAt.isAcceptableOrUnknown(
              data['received_at']!, _receivedAtMeta));
    } else if (isInserting) {
      context.missing(_receivedAtMeta);
    }
    if (data.containsKey('device_mac')) {
      context.handle(_deviceMacMeta,
          deviceMac.isAcceptableOrUnknown(data['device_mac']!, _deviceMacMeta));
    } else if (isInserting) {
      context.missing(_deviceMacMeta);
    }
    if (data.containsKey('msg_type')) {
      context.handle(_msgTypeMeta,
          msgType.isAcceptableOrUnknown(data['msg_type']!, _msgTypeMeta));
    } else if (isInserting) {
      context.missing(_msgTypeMeta);
    }
    if (data.containsKey('event_type')) {
      context.handle(_eventTypeMeta,
          eventType.isAcceptableOrUnknown(data['event_type']!, _eventTypeMeta));
    }
    if (data.containsKey('event_code')) {
      context.handle(_eventCodeMeta,
          eventCode.isAcceptableOrUnknown(data['event_code']!, _eventCodeMeta));
    }
    if (data.containsKey('severity')) {
      context.handle(_severityMeta,
          severity.isAcceptableOrUnknown(data['severity']!, _severityMeta));
    } else if (isInserting) {
      context.missing(_severityMeta);
    }
    if (data.containsKey('detail_json')) {
      context.handle(
          _detailJsonMeta,
          detailJson.isAcceptableOrUnknown(
              data['detail_json']!, _detailJsonMeta));
    } else if (isInserting) {
      context.missing(_detailJsonMeta);
    }
    if (data.containsKey('packet_id')) {
      context.handle(_packetIdMeta,
          packetId.isAcceptableOrUnknown(data['packet_id']!, _packetIdMeta));
    }
    if (data.containsKey('error_kind')) {
      context.handle(_errorKindMeta,
          errorKind.isAcceptableOrUnknown(data['error_kind']!, _errorKindMeta));
    }
    if (data.containsKey('acked_at')) {
      context.handle(_ackedAtMeta,
          ackedAt.isAcceptableOrUnknown(data['acked_at']!, _ackedAtMeta));
    }
    if (data.containsKey('dev_seq')) {
      context.handle(_devSeqMeta,
          devSeq.isAcceptableOrUnknown(data['dev_seq']!, _devSeqMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DeviceEvent map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceEvent(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      receivedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}received_at'])!,
      deviceMac: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_mac'])!,
      msgType: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}msg_type'])!,
      eventType: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}event_type']),
      eventCode: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}event_code']),
      severity: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}severity'])!,
      detailJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}detail_json'])!,
      packetId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}packet_id']),
      errorKind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}error_kind']),
      ackedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}acked_at']),
      devSeq: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}dev_seq']),
    );
  }

  @override
  $DeviceEventsTable createAlias(String alias) {
    return $DeviceEventsTable(attachedDatabase, alias);
  }
}

class DeviceEvent extends DataClass implements Insertable<DeviceEvent> {
  final int id;
  final DateTime receivedAt;
  final String deviceMac;
  final int msgType;
  final int? eventType;
  final int? eventCode;
  final int severity;
  final String detailJson;
  final int? packetId;
  final String? errorKind;
  final DateTime? ackedAt;
  final int? devSeq;
  const DeviceEvent(
      {required this.id,
      required this.receivedAt,
      required this.deviceMac,
      required this.msgType,
      this.eventType,
      this.eventCode,
      required this.severity,
      required this.detailJson,
      this.packetId,
      this.errorKind,
      this.ackedAt,
      this.devSeq});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['received_at'] = Variable<DateTime>(receivedAt);
    map['device_mac'] = Variable<String>(deviceMac);
    map['msg_type'] = Variable<int>(msgType);
    if (!nullToAbsent || eventType != null) {
      map['event_type'] = Variable<int>(eventType);
    }
    if (!nullToAbsent || eventCode != null) {
      map['event_code'] = Variable<int>(eventCode);
    }
    map['severity'] = Variable<int>(severity);
    map['detail_json'] = Variable<String>(detailJson);
    if (!nullToAbsent || packetId != null) {
      map['packet_id'] = Variable<int>(packetId);
    }
    if (!nullToAbsent || errorKind != null) {
      map['error_kind'] = Variable<String>(errorKind);
    }
    if (!nullToAbsent || ackedAt != null) {
      map['acked_at'] = Variable<DateTime>(ackedAt);
    }
    if (!nullToAbsent || devSeq != null) {
      map['dev_seq'] = Variable<int>(devSeq);
    }
    return map;
  }

  DeviceEventsCompanion toCompanion(bool nullToAbsent) {
    return DeviceEventsCompanion(
      id: Value(id),
      receivedAt: Value(receivedAt),
      deviceMac: Value(deviceMac),
      msgType: Value(msgType),
      eventType: eventType == null && nullToAbsent
          ? const Value.absent()
          : Value(eventType),
      eventCode: eventCode == null && nullToAbsent
          ? const Value.absent()
          : Value(eventCode),
      severity: Value(severity),
      detailJson: Value(detailJson),
      packetId: packetId == null && nullToAbsent
          ? const Value.absent()
          : Value(packetId),
      errorKind: errorKind == null && nullToAbsent
          ? const Value.absent()
          : Value(errorKind),
      ackedAt: ackedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(ackedAt),
      devSeq:
          devSeq == null && nullToAbsent ? const Value.absent() : Value(devSeq),
    );
  }

  factory DeviceEvent.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceEvent(
      id: serializer.fromJson<int>(json['id']),
      receivedAt: serializer.fromJson<DateTime>(json['receivedAt']),
      deviceMac: serializer.fromJson<String>(json['deviceMac']),
      msgType: serializer.fromJson<int>(json['msgType']),
      eventType: serializer.fromJson<int?>(json['eventType']),
      eventCode: serializer.fromJson<int?>(json['eventCode']),
      severity: serializer.fromJson<int>(json['severity']),
      detailJson: serializer.fromJson<String>(json['detailJson']),
      packetId: serializer.fromJson<int?>(json['packetId']),
      errorKind: serializer.fromJson<String?>(json['errorKind']),
      ackedAt: serializer.fromJson<DateTime?>(json['ackedAt']),
      devSeq: serializer.fromJson<int?>(json['devSeq']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'receivedAt': serializer.toJson<DateTime>(receivedAt),
      'deviceMac': serializer.toJson<String>(deviceMac),
      'msgType': serializer.toJson<int>(msgType),
      'eventType': serializer.toJson<int?>(eventType),
      'eventCode': serializer.toJson<int?>(eventCode),
      'severity': serializer.toJson<int>(severity),
      'detailJson': serializer.toJson<String>(detailJson),
      'packetId': serializer.toJson<int?>(packetId),
      'errorKind': serializer.toJson<String?>(errorKind),
      'ackedAt': serializer.toJson<DateTime?>(ackedAt),
      'devSeq': serializer.toJson<int?>(devSeq),
    };
  }

  DeviceEvent copyWith(
          {int? id,
          DateTime? receivedAt,
          String? deviceMac,
          int? msgType,
          Value<int?> eventType = const Value.absent(),
          Value<int?> eventCode = const Value.absent(),
          int? severity,
          String? detailJson,
          Value<int?> packetId = const Value.absent(),
          Value<String?> errorKind = const Value.absent(),
          Value<DateTime?> ackedAt = const Value.absent(),
          Value<int?> devSeq = const Value.absent()}) =>
      DeviceEvent(
        id: id ?? this.id,
        receivedAt: receivedAt ?? this.receivedAt,
        deviceMac: deviceMac ?? this.deviceMac,
        msgType: msgType ?? this.msgType,
        eventType: eventType.present ? eventType.value : this.eventType,
        eventCode: eventCode.present ? eventCode.value : this.eventCode,
        severity: severity ?? this.severity,
        detailJson: detailJson ?? this.detailJson,
        packetId: packetId.present ? packetId.value : this.packetId,
        errorKind: errorKind.present ? errorKind.value : this.errorKind,
        ackedAt: ackedAt.present ? ackedAt.value : this.ackedAt,
        devSeq: devSeq.present ? devSeq.value : this.devSeq,
      );
  DeviceEvent copyWithCompanion(DeviceEventsCompanion data) {
    return DeviceEvent(
      id: data.id.present ? data.id.value : this.id,
      receivedAt:
          data.receivedAt.present ? data.receivedAt.value : this.receivedAt,
      deviceMac: data.deviceMac.present ? data.deviceMac.value : this.deviceMac,
      msgType: data.msgType.present ? data.msgType.value : this.msgType,
      eventType: data.eventType.present ? data.eventType.value : this.eventType,
      eventCode: data.eventCode.present ? data.eventCode.value : this.eventCode,
      severity: data.severity.present ? data.severity.value : this.severity,
      detailJson:
          data.detailJson.present ? data.detailJson.value : this.detailJson,
      packetId: data.packetId.present ? data.packetId.value : this.packetId,
      errorKind: data.errorKind.present ? data.errorKind.value : this.errorKind,
      ackedAt: data.ackedAt.present ? data.ackedAt.value : this.ackedAt,
      devSeq: data.devSeq.present ? data.devSeq.value : this.devSeq,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceEvent(')
          ..write('id: $id, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('deviceMac: $deviceMac, ')
          ..write('msgType: $msgType, ')
          ..write('eventType: $eventType, ')
          ..write('eventCode: $eventCode, ')
          ..write('severity: $severity, ')
          ..write('detailJson: $detailJson, ')
          ..write('packetId: $packetId, ')
          ..write('errorKind: $errorKind, ')
          ..write('ackedAt: $ackedAt, ')
          ..write('devSeq: $devSeq')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, receivedAt, deviceMac, msgType, eventType,
      eventCode, severity, detailJson, packetId, errorKind, ackedAt, devSeq);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceEvent &&
          other.id == this.id &&
          other.receivedAt == this.receivedAt &&
          other.deviceMac == this.deviceMac &&
          other.msgType == this.msgType &&
          other.eventType == this.eventType &&
          other.eventCode == this.eventCode &&
          other.severity == this.severity &&
          other.detailJson == this.detailJson &&
          other.packetId == this.packetId &&
          other.errorKind == this.errorKind &&
          other.ackedAt == this.ackedAt &&
          other.devSeq == this.devSeq);
}

class DeviceEventsCompanion extends UpdateCompanion<DeviceEvent> {
  final Value<int> id;
  final Value<DateTime> receivedAt;
  final Value<String> deviceMac;
  final Value<int> msgType;
  final Value<int?> eventType;
  final Value<int?> eventCode;
  final Value<int> severity;
  final Value<String> detailJson;
  final Value<int?> packetId;
  final Value<String?> errorKind;
  final Value<DateTime?> ackedAt;
  final Value<int?> devSeq;
  const DeviceEventsCompanion({
    this.id = const Value.absent(),
    this.receivedAt = const Value.absent(),
    this.deviceMac = const Value.absent(),
    this.msgType = const Value.absent(),
    this.eventType = const Value.absent(),
    this.eventCode = const Value.absent(),
    this.severity = const Value.absent(),
    this.detailJson = const Value.absent(),
    this.packetId = const Value.absent(),
    this.errorKind = const Value.absent(),
    this.ackedAt = const Value.absent(),
    this.devSeq = const Value.absent(),
  });
  DeviceEventsCompanion.insert({
    this.id = const Value.absent(),
    required DateTime receivedAt,
    required String deviceMac,
    required int msgType,
    this.eventType = const Value.absent(),
    this.eventCode = const Value.absent(),
    required int severity,
    required String detailJson,
    this.packetId = const Value.absent(),
    this.errorKind = const Value.absent(),
    this.ackedAt = const Value.absent(),
    this.devSeq = const Value.absent(),
  })  : receivedAt = Value(receivedAt),
        deviceMac = Value(deviceMac),
        msgType = Value(msgType),
        severity = Value(severity),
        detailJson = Value(detailJson);
  static Insertable<DeviceEvent> custom({
    Expression<int>? id,
    Expression<DateTime>? receivedAt,
    Expression<String>? deviceMac,
    Expression<int>? msgType,
    Expression<int>? eventType,
    Expression<int>? eventCode,
    Expression<int>? severity,
    Expression<String>? detailJson,
    Expression<int>? packetId,
    Expression<String>? errorKind,
    Expression<DateTime>? ackedAt,
    Expression<int>? devSeq,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (receivedAt != null) 'received_at': receivedAt,
      if (deviceMac != null) 'device_mac': deviceMac,
      if (msgType != null) 'msg_type': msgType,
      if (eventType != null) 'event_type': eventType,
      if (eventCode != null) 'event_code': eventCode,
      if (severity != null) 'severity': severity,
      if (detailJson != null) 'detail_json': detailJson,
      if (packetId != null) 'packet_id': packetId,
      if (errorKind != null) 'error_kind': errorKind,
      if (ackedAt != null) 'acked_at': ackedAt,
      if (devSeq != null) 'dev_seq': devSeq,
    });
  }

  DeviceEventsCompanion copyWith(
      {Value<int>? id,
      Value<DateTime>? receivedAt,
      Value<String>? deviceMac,
      Value<int>? msgType,
      Value<int?>? eventType,
      Value<int?>? eventCode,
      Value<int>? severity,
      Value<String>? detailJson,
      Value<int?>? packetId,
      Value<String?>? errorKind,
      Value<DateTime?>? ackedAt,
      Value<int?>? devSeq}) {
    return DeviceEventsCompanion(
      id: id ?? this.id,
      receivedAt: receivedAt ?? this.receivedAt,
      deviceMac: deviceMac ?? this.deviceMac,
      msgType: msgType ?? this.msgType,
      eventType: eventType ?? this.eventType,
      eventCode: eventCode ?? this.eventCode,
      severity: severity ?? this.severity,
      detailJson: detailJson ?? this.detailJson,
      packetId: packetId ?? this.packetId,
      errorKind: errorKind ?? this.errorKind,
      ackedAt: ackedAt ?? this.ackedAt,
      devSeq: devSeq ?? this.devSeq,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (receivedAt.present) {
      map['received_at'] = Variable<DateTime>(receivedAt.value);
    }
    if (deviceMac.present) {
      map['device_mac'] = Variable<String>(deviceMac.value);
    }
    if (msgType.present) {
      map['msg_type'] = Variable<int>(msgType.value);
    }
    if (eventType.present) {
      map['event_type'] = Variable<int>(eventType.value);
    }
    if (eventCode.present) {
      map['event_code'] = Variable<int>(eventCode.value);
    }
    if (severity.present) {
      map['severity'] = Variable<int>(severity.value);
    }
    if (detailJson.present) {
      map['detail_json'] = Variable<String>(detailJson.value);
    }
    if (packetId.present) {
      map['packet_id'] = Variable<int>(packetId.value);
    }
    if (errorKind.present) {
      map['error_kind'] = Variable<String>(errorKind.value);
    }
    if (ackedAt.present) {
      map['acked_at'] = Variable<DateTime>(ackedAt.value);
    }
    if (devSeq.present) {
      map['dev_seq'] = Variable<int>(devSeq.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeviceEventsCompanion(')
          ..write('id: $id, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('deviceMac: $deviceMac, ')
          ..write('msgType: $msgType, ')
          ..write('eventType: $eventType, ')
          ..write('eventCode: $eventCode, ')
          ..write('severity: $severity, ')
          ..write('detailJson: $detailJson, ')
          ..write('packetId: $packetId, ')
          ..write('errorKind: $errorKind, ')
          ..write('ackedAt: $ackedAt, ')
          ..write('devSeq: $devSeq')
          ..write(')'))
        .toString();
  }
}

class $OtaRunsTable extends OtaRuns with TableInfo<$OtaRunsTable, OtaRun> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OtaRunsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _runIdMeta = const VerificationMeta('runId');
  @override
  late final GeneratedColumn<String> runId = GeneratedColumn<String>(
      'run_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _startedAtMeta =
      const VerificationMeta('startedAt');
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
      'started_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _endedAtMeta =
      const VerificationMeta('endedAt');
  @override
  late final GeneratedColumn<DateTime> endedAt = GeneratedColumn<DateTime>(
      'ended_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _startedByMeta =
      const VerificationMeta('startedBy');
  @override
  late final GeneratedColumn<String> startedBy = GeneratedColumn<String>(
      'started_by', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
      'source', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('manual'));
  static const VerificationMeta _publishedByMeta =
      const VerificationMeta('publishedBy');
  @override
  late final GeneratedColumn<String> publishedBy = GeneratedColumn<String>(
      'published_by', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _allPhasesMeta =
      const VerificationMeta('allPhases');
  @override
  late final GeneratedColumn<bool> allPhases = GeneratedColumn<bool>(
      'all_phases', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: true,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("all_phases" IN (0, 1))'));
  static const VerificationMeta _targetMeta = const VerificationMeta('target');
  @override
  late final GeneratedColumn<String> target = GeneratedColumn<String>(
      'target', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _familiesMeta =
      const VerificationMeta('families');
  @override
  late final GeneratedColumn<String> families = GeneratedColumn<String>(
      'families', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _outcomeMeta =
      const VerificationMeta('outcome');
  @override
  late final GeneratedColumn<String> outcome = GeneratedColumn<String>(
      'outcome', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _messageMeta =
      const VerificationMeta('message');
  @override
  late final GeneratedColumn<String> message = GeneratedColumn<String>(
      'message', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _syncedAtMeta =
      const VerificationMeta('syncedAt');
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
      'synced_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        runId,
        startedAt,
        endedAt,
        startedBy,
        source,
        publishedBy,
        allPhases,
        target,
        families,
        outcome,
        message,
        syncedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ota_runs';
  @override
  VerificationContext validateIntegrity(Insertable<OtaRun> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('run_id')) {
      context.handle(
          _runIdMeta, runId.isAcceptableOrUnknown(data['run_id']!, _runIdMeta));
    } else if (isInserting) {
      context.missing(_runIdMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(_startedAtMeta,
          startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta));
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('ended_at')) {
      context.handle(_endedAtMeta,
          endedAt.isAcceptableOrUnknown(data['ended_at']!, _endedAtMeta));
    }
    if (data.containsKey('started_by')) {
      context.handle(_startedByMeta,
          startedBy.isAcceptableOrUnknown(data['started_by']!, _startedByMeta));
    } else if (isInserting) {
      context.missing(_startedByMeta);
    }
    if (data.containsKey('source')) {
      context.handle(_sourceMeta,
          source.isAcceptableOrUnknown(data['source']!, _sourceMeta));
    }
    if (data.containsKey('published_by')) {
      context.handle(
          _publishedByMeta,
          publishedBy.isAcceptableOrUnknown(
              data['published_by']!, _publishedByMeta));
    }
    if (data.containsKey('all_phases')) {
      context.handle(_allPhasesMeta,
          allPhases.isAcceptableOrUnknown(data['all_phases']!, _allPhasesMeta));
    } else if (isInserting) {
      context.missing(_allPhasesMeta);
    }
    if (data.containsKey('target')) {
      context.handle(_targetMeta,
          target.isAcceptableOrUnknown(data['target']!, _targetMeta));
    } else if (isInserting) {
      context.missing(_targetMeta);
    }
    if (data.containsKey('families')) {
      context.handle(_familiesMeta,
          families.isAcceptableOrUnknown(data['families']!, _familiesMeta));
    } else if (isInserting) {
      context.missing(_familiesMeta);
    }
    if (data.containsKey('outcome')) {
      context.handle(_outcomeMeta,
          outcome.isAcceptableOrUnknown(data['outcome']!, _outcomeMeta));
    }
    if (data.containsKey('message')) {
      context.handle(_messageMeta,
          message.isAcceptableOrUnknown(data['message']!, _messageMeta));
    }
    if (data.containsKey('synced_at')) {
      context.handle(_syncedAtMeta,
          syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {runId};
  @override
  OtaRun map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OtaRun(
      runId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}run_id'])!,
      startedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}started_at'])!,
      endedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}ended_at']),
      startedBy: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}started_by'])!,
      source: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source'])!,
      publishedBy: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}published_by']),
      allPhases: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}all_phases'])!,
      target: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}target'])!,
      families: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}families'])!,
      outcome: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}outcome']),
      message: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}message']),
      syncedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}synced_at']),
    );
  }

  @override
  $OtaRunsTable createAlias(String alias) {
    return $OtaRunsTable(attachedDatabase, alias);
  }
}

class OtaRun extends DataClass implements Insertable<OtaRun> {
  /// Random, unique also in the cloud (16 hex digits).
  final String runId;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// Audit actor who started it: 'master' | 'admin' | 'system', or
  /// 'remote:<name>' for a user's phone (docs/ota/ota-internet-plan.md §5.4).
  final String startedBy;

  /// Where the image came from: 'manual' (a file chosen on the tablet) or
  /// 'internet' (a published release, docs/ota/ota-internet-plan.md).
  final String source;

  /// Who published the release ("tallesaugusto · MacBook-Pro · 4706fbb");
  /// null for a manual image.
  final String? publishedBy;

  /// "Atualizar tudo" (board → nodes → detectors).
  final bool allPhases;
  final String target;
  final String families;

  /// 'done' | 'partial' | 'failed' | 'cancelled' | 'stopped'; null = running.
  final String? outcome;
  final String? message;
  final DateTime? syncedAt;
  const OtaRun(
      {required this.runId,
      required this.startedAt,
      this.endedAt,
      required this.startedBy,
      required this.source,
      this.publishedBy,
      required this.allPhases,
      required this.target,
      required this.families,
      this.outcome,
      this.message,
      this.syncedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['run_id'] = Variable<String>(runId);
    map['started_at'] = Variable<DateTime>(startedAt);
    if (!nullToAbsent || endedAt != null) {
      map['ended_at'] = Variable<DateTime>(endedAt);
    }
    map['started_by'] = Variable<String>(startedBy);
    map['source'] = Variable<String>(source);
    if (!nullToAbsent || publishedBy != null) {
      map['published_by'] = Variable<String>(publishedBy);
    }
    map['all_phases'] = Variable<bool>(allPhases);
    map['target'] = Variable<String>(target);
    map['families'] = Variable<String>(families);
    if (!nullToAbsent || outcome != null) {
      map['outcome'] = Variable<String>(outcome);
    }
    if (!nullToAbsent || message != null) {
      map['message'] = Variable<String>(message);
    }
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    return map;
  }

  OtaRunsCompanion toCompanion(bool nullToAbsent) {
    return OtaRunsCompanion(
      runId: Value(runId),
      startedAt: Value(startedAt),
      endedAt: endedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAt),
      startedBy: Value(startedBy),
      source: Value(source),
      publishedBy: publishedBy == null && nullToAbsent
          ? const Value.absent()
          : Value(publishedBy),
      allPhases: Value(allPhases),
      target: Value(target),
      families: Value(families),
      outcome: outcome == null && nullToAbsent
          ? const Value.absent()
          : Value(outcome),
      message: message == null && nullToAbsent
          ? const Value.absent()
          : Value(message),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
    );
  }

  factory OtaRun.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OtaRun(
      runId: serializer.fromJson<String>(json['runId']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      endedAt: serializer.fromJson<DateTime?>(json['endedAt']),
      startedBy: serializer.fromJson<String>(json['startedBy']),
      source: serializer.fromJson<String>(json['source']),
      publishedBy: serializer.fromJson<String?>(json['publishedBy']),
      allPhases: serializer.fromJson<bool>(json['allPhases']),
      target: serializer.fromJson<String>(json['target']),
      families: serializer.fromJson<String>(json['families']),
      outcome: serializer.fromJson<String?>(json['outcome']),
      message: serializer.fromJson<String?>(json['message']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'runId': serializer.toJson<String>(runId),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'endedAt': serializer.toJson<DateTime?>(endedAt),
      'startedBy': serializer.toJson<String>(startedBy),
      'source': serializer.toJson<String>(source),
      'publishedBy': serializer.toJson<String?>(publishedBy),
      'allPhases': serializer.toJson<bool>(allPhases),
      'target': serializer.toJson<String>(target),
      'families': serializer.toJson<String>(families),
      'outcome': serializer.toJson<String?>(outcome),
      'message': serializer.toJson<String?>(message),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
    };
  }

  OtaRun copyWith(
          {String? runId,
          DateTime? startedAt,
          Value<DateTime?> endedAt = const Value.absent(),
          String? startedBy,
          String? source,
          Value<String?> publishedBy = const Value.absent(),
          bool? allPhases,
          String? target,
          String? families,
          Value<String?> outcome = const Value.absent(),
          Value<String?> message = const Value.absent(),
          Value<DateTime?> syncedAt = const Value.absent()}) =>
      OtaRun(
        runId: runId ?? this.runId,
        startedAt: startedAt ?? this.startedAt,
        endedAt: endedAt.present ? endedAt.value : this.endedAt,
        startedBy: startedBy ?? this.startedBy,
        source: source ?? this.source,
        publishedBy: publishedBy.present ? publishedBy.value : this.publishedBy,
        allPhases: allPhases ?? this.allPhases,
        target: target ?? this.target,
        families: families ?? this.families,
        outcome: outcome.present ? outcome.value : this.outcome,
        message: message.present ? message.value : this.message,
        syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
      );
  OtaRun copyWithCompanion(OtaRunsCompanion data) {
    return OtaRun(
      runId: data.runId.present ? data.runId.value : this.runId,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      endedAt: data.endedAt.present ? data.endedAt.value : this.endedAt,
      startedBy: data.startedBy.present ? data.startedBy.value : this.startedBy,
      source: data.source.present ? data.source.value : this.source,
      publishedBy:
          data.publishedBy.present ? data.publishedBy.value : this.publishedBy,
      allPhases: data.allPhases.present ? data.allPhases.value : this.allPhases,
      target: data.target.present ? data.target.value : this.target,
      families: data.families.present ? data.families.value : this.families,
      outcome: data.outcome.present ? data.outcome.value : this.outcome,
      message: data.message.present ? data.message.value : this.message,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OtaRun(')
          ..write('runId: $runId, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('startedBy: $startedBy, ')
          ..write('source: $source, ')
          ..write('publishedBy: $publishedBy, ')
          ..write('allPhases: $allPhases, ')
          ..write('target: $target, ')
          ..write('families: $families, ')
          ..write('outcome: $outcome, ')
          ..write('message: $message, ')
          ..write('syncedAt: $syncedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(runId, startedAt, endedAt, startedBy, source,
      publishedBy, allPhases, target, families, outcome, message, syncedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OtaRun &&
          other.runId == this.runId &&
          other.startedAt == this.startedAt &&
          other.endedAt == this.endedAt &&
          other.startedBy == this.startedBy &&
          other.source == this.source &&
          other.publishedBy == this.publishedBy &&
          other.allPhases == this.allPhases &&
          other.target == this.target &&
          other.families == this.families &&
          other.outcome == this.outcome &&
          other.message == this.message &&
          other.syncedAt == this.syncedAt);
}

class OtaRunsCompanion extends UpdateCompanion<OtaRun> {
  final Value<String> runId;
  final Value<DateTime> startedAt;
  final Value<DateTime?> endedAt;
  final Value<String> startedBy;
  final Value<String> source;
  final Value<String?> publishedBy;
  final Value<bool> allPhases;
  final Value<String> target;
  final Value<String> families;
  final Value<String?> outcome;
  final Value<String?> message;
  final Value<DateTime?> syncedAt;
  final Value<int> rowid;
  const OtaRunsCompanion({
    this.runId = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.endedAt = const Value.absent(),
    this.startedBy = const Value.absent(),
    this.source = const Value.absent(),
    this.publishedBy = const Value.absent(),
    this.allPhases = const Value.absent(),
    this.target = const Value.absent(),
    this.families = const Value.absent(),
    this.outcome = const Value.absent(),
    this.message = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OtaRunsCompanion.insert({
    required String runId,
    required DateTime startedAt,
    this.endedAt = const Value.absent(),
    required String startedBy,
    this.source = const Value.absent(),
    this.publishedBy = const Value.absent(),
    required bool allPhases,
    required String target,
    required String families,
    this.outcome = const Value.absent(),
    this.message = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : runId = Value(runId),
        startedAt = Value(startedAt),
        startedBy = Value(startedBy),
        allPhases = Value(allPhases),
        target = Value(target),
        families = Value(families);
  static Insertable<OtaRun> custom({
    Expression<String>? runId,
    Expression<DateTime>? startedAt,
    Expression<DateTime>? endedAt,
    Expression<String>? startedBy,
    Expression<String>? source,
    Expression<String>? publishedBy,
    Expression<bool>? allPhases,
    Expression<String>? target,
    Expression<String>? families,
    Expression<String>? outcome,
    Expression<String>? message,
    Expression<DateTime>? syncedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (runId != null) 'run_id': runId,
      if (startedAt != null) 'started_at': startedAt,
      if (endedAt != null) 'ended_at': endedAt,
      if (startedBy != null) 'started_by': startedBy,
      if (source != null) 'source': source,
      if (publishedBy != null) 'published_by': publishedBy,
      if (allPhases != null) 'all_phases': allPhases,
      if (target != null) 'target': target,
      if (families != null) 'families': families,
      if (outcome != null) 'outcome': outcome,
      if (message != null) 'message': message,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OtaRunsCompanion copyWith(
      {Value<String>? runId,
      Value<DateTime>? startedAt,
      Value<DateTime?>? endedAt,
      Value<String>? startedBy,
      Value<String>? source,
      Value<String?>? publishedBy,
      Value<bool>? allPhases,
      Value<String>? target,
      Value<String>? families,
      Value<String?>? outcome,
      Value<String?>? message,
      Value<DateTime?>? syncedAt,
      Value<int>? rowid}) {
    return OtaRunsCompanion(
      runId: runId ?? this.runId,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      startedBy: startedBy ?? this.startedBy,
      source: source ?? this.source,
      publishedBy: publishedBy ?? this.publishedBy,
      allPhases: allPhases ?? this.allPhases,
      target: target ?? this.target,
      families: families ?? this.families,
      outcome: outcome ?? this.outcome,
      message: message ?? this.message,
      syncedAt: syncedAt ?? this.syncedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (runId.present) {
      map['run_id'] = Variable<String>(runId.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (endedAt.present) {
      map['ended_at'] = Variable<DateTime>(endedAt.value);
    }
    if (startedBy.present) {
      map['started_by'] = Variable<String>(startedBy.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (publishedBy.present) {
      map['published_by'] = Variable<String>(publishedBy.value);
    }
    if (allPhases.present) {
      map['all_phases'] = Variable<bool>(allPhases.value);
    }
    if (target.present) {
      map['target'] = Variable<String>(target.value);
    }
    if (families.present) {
      map['families'] = Variable<String>(families.value);
    }
    if (outcome.present) {
      map['outcome'] = Variable<String>(outcome.value);
    }
    if (message.present) {
      map['message'] = Variable<String>(message.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OtaRunsCompanion(')
          ..write('runId: $runId, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('startedBy: $startedBy, ')
          ..write('source: $source, ')
          ..write('publishedBy: $publishedBy, ')
          ..write('allPhases: $allPhases, ')
          ..write('target: $target, ')
          ..write('families: $families, ')
          ..write('outcome: $outcome, ')
          ..write('message: $message, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OtaRunUnitsTable extends OtaRunUnits
    with TableInfo<$OtaRunUnitsTable, OtaRunUnit> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OtaRunUnitsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _runIdMeta = const VerificationMeta('runId');
  @override
  late final GeneratedColumn<String> runId = GeneratedColumn<String>(
      'run_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _unitKeyMeta =
      const VerificationMeta('unitKey');
  @override
  late final GeneratedColumn<String> unitKey = GeneratedColumn<String>(
      'unit_key', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _familyMeta = const VerificationMeta('family');
  @override
  late final GeneratedColumn<String> family = GeneratedColumn<String>(
      'family', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _versionBeforeMeta =
      const VerificationMeta('versionBefore');
  @override
  late final GeneratedColumn<String> versionBefore = GeneratedColumn<String>(
      'version_before', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _versionAfterMeta =
      const VerificationMeta('versionAfter');
  @override
  late final GeneratedColumn<String> versionAfter = GeneratedColumn<String>(
      'version_after', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
      'state', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _attemptsMeta =
      const VerificationMeta('attempts');
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
      'attempts', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _reasonRawMeta =
      const VerificationMeta('reasonRaw');
  @override
  late final GeneratedColumn<int> reasonRaw = GeneratedColumn<int>(
      'reason_raw', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
      'note', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _syncedAtMeta =
      const VerificationMeta('syncedAt');
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
      'synced_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        runId,
        unitKey,
        family,
        versionBefore,
        versionAfter,
        state,
        attempts,
        reasonRaw,
        note,
        updatedAt,
        syncedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ota_run_units';
  @override
  VerificationContext validateIntegrity(Insertable<OtaRunUnit> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('run_id')) {
      context.handle(
          _runIdMeta, runId.isAcceptableOrUnknown(data['run_id']!, _runIdMeta));
    } else if (isInserting) {
      context.missing(_runIdMeta);
    }
    if (data.containsKey('unit_key')) {
      context.handle(_unitKeyMeta,
          unitKey.isAcceptableOrUnknown(data['unit_key']!, _unitKeyMeta));
    } else if (isInserting) {
      context.missing(_unitKeyMeta);
    }
    if (data.containsKey('family')) {
      context.handle(_familyMeta,
          family.isAcceptableOrUnknown(data['family']!, _familyMeta));
    } else if (isInserting) {
      context.missing(_familyMeta);
    }
    if (data.containsKey('version_before')) {
      context.handle(
          _versionBeforeMeta,
          versionBefore.isAcceptableOrUnknown(
              data['version_before']!, _versionBeforeMeta));
    } else if (isInserting) {
      context.missing(_versionBeforeMeta);
    }
    if (data.containsKey('version_after')) {
      context.handle(
          _versionAfterMeta,
          versionAfter.isAcceptableOrUnknown(
              data['version_after']!, _versionAfterMeta));
    } else if (isInserting) {
      context.missing(_versionAfterMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
          _stateMeta, state.isAcceptableOrUnknown(data['state']!, _stateMeta));
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(_attemptsMeta,
          attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta));
    } else if (isInserting) {
      context.missing(_attemptsMeta);
    }
    if (data.containsKey('reason_raw')) {
      context.handle(_reasonRawMeta,
          reasonRaw.isAcceptableOrUnknown(data['reason_raw']!, _reasonRawMeta));
    } else if (isInserting) {
      context.missing(_reasonRawMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
          _noteMeta, note.isAcceptableOrUnknown(data['note']!, _noteMeta));
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('synced_at')) {
      context.handle(_syncedAtMeta,
          syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {runId, unitKey};
  @override
  OtaRunUnit map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OtaRunUnit(
      runId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}run_id'])!,
      unitKey: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}unit_key'])!,
      family: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}family'])!,
      versionBefore: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}version_before'])!,
      versionAfter: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}version_after'])!,
      state: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}state'])!,
      attempts: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}attempts'])!,
      reasonRaw: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}reason_raw'])!,
      note: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}note']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}updated_at'])!,
      syncedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}synced_at']),
    );
  }

  @override
  $OtaRunUnitsTable createAlias(String alias) {
    return $OtaRunUnitsTable(attachedDatabase, alias);
  }
}

class OtaRunUnit extends DataClass implements Insertable<OtaRunUnit> {
  final String runId;
  final String unitKey;
  final String family;
  final String versionBefore;
  final String versionAfter;

  /// SafrOtaUnitState name: waiting … done | failed | skipped.
  final String state;
  final int attempts;
  final int reasonRaw;
  final String? note;
  final DateTime updatedAt;
  final DateTime? syncedAt;
  const OtaRunUnit(
      {required this.runId,
      required this.unitKey,
      required this.family,
      required this.versionBefore,
      required this.versionAfter,
      required this.state,
      required this.attempts,
      required this.reasonRaw,
      this.note,
      required this.updatedAt,
      this.syncedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['run_id'] = Variable<String>(runId);
    map['unit_key'] = Variable<String>(unitKey);
    map['family'] = Variable<String>(family);
    map['version_before'] = Variable<String>(versionBefore);
    map['version_after'] = Variable<String>(versionAfter);
    map['state'] = Variable<String>(state);
    map['attempts'] = Variable<int>(attempts);
    map['reason_raw'] = Variable<int>(reasonRaw);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    return map;
  }

  OtaRunUnitsCompanion toCompanion(bool nullToAbsent) {
    return OtaRunUnitsCompanion(
      runId: Value(runId),
      unitKey: Value(unitKey),
      family: Value(family),
      versionBefore: Value(versionBefore),
      versionAfter: Value(versionAfter),
      state: Value(state),
      attempts: Value(attempts),
      reasonRaw: Value(reasonRaw),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      updatedAt: Value(updatedAt),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
    );
  }

  factory OtaRunUnit.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OtaRunUnit(
      runId: serializer.fromJson<String>(json['runId']),
      unitKey: serializer.fromJson<String>(json['unitKey']),
      family: serializer.fromJson<String>(json['family']),
      versionBefore: serializer.fromJson<String>(json['versionBefore']),
      versionAfter: serializer.fromJson<String>(json['versionAfter']),
      state: serializer.fromJson<String>(json['state']),
      attempts: serializer.fromJson<int>(json['attempts']),
      reasonRaw: serializer.fromJson<int>(json['reasonRaw']),
      note: serializer.fromJson<String?>(json['note']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'runId': serializer.toJson<String>(runId),
      'unitKey': serializer.toJson<String>(unitKey),
      'family': serializer.toJson<String>(family),
      'versionBefore': serializer.toJson<String>(versionBefore),
      'versionAfter': serializer.toJson<String>(versionAfter),
      'state': serializer.toJson<String>(state),
      'attempts': serializer.toJson<int>(attempts),
      'reasonRaw': serializer.toJson<int>(reasonRaw),
      'note': serializer.toJson<String?>(note),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
    };
  }

  OtaRunUnit copyWith(
          {String? runId,
          String? unitKey,
          String? family,
          String? versionBefore,
          String? versionAfter,
          String? state,
          int? attempts,
          int? reasonRaw,
          Value<String?> note = const Value.absent(),
          DateTime? updatedAt,
          Value<DateTime?> syncedAt = const Value.absent()}) =>
      OtaRunUnit(
        runId: runId ?? this.runId,
        unitKey: unitKey ?? this.unitKey,
        family: family ?? this.family,
        versionBefore: versionBefore ?? this.versionBefore,
        versionAfter: versionAfter ?? this.versionAfter,
        state: state ?? this.state,
        attempts: attempts ?? this.attempts,
        reasonRaw: reasonRaw ?? this.reasonRaw,
        note: note.present ? note.value : this.note,
        updatedAt: updatedAt ?? this.updatedAt,
        syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
      );
  OtaRunUnit copyWithCompanion(OtaRunUnitsCompanion data) {
    return OtaRunUnit(
      runId: data.runId.present ? data.runId.value : this.runId,
      unitKey: data.unitKey.present ? data.unitKey.value : this.unitKey,
      family: data.family.present ? data.family.value : this.family,
      versionBefore: data.versionBefore.present
          ? data.versionBefore.value
          : this.versionBefore,
      versionAfter: data.versionAfter.present
          ? data.versionAfter.value
          : this.versionAfter,
      state: data.state.present ? data.state.value : this.state,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      reasonRaw: data.reasonRaw.present ? data.reasonRaw.value : this.reasonRaw,
      note: data.note.present ? data.note.value : this.note,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OtaRunUnit(')
          ..write('runId: $runId, ')
          ..write('unitKey: $unitKey, ')
          ..write('family: $family, ')
          ..write('versionBefore: $versionBefore, ')
          ..write('versionAfter: $versionAfter, ')
          ..write('state: $state, ')
          ..write('attempts: $attempts, ')
          ..write('reasonRaw: $reasonRaw, ')
          ..write('note: $note, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('syncedAt: $syncedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(runId, unitKey, family, versionBefore,
      versionAfter, state, attempts, reasonRaw, note, updatedAt, syncedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OtaRunUnit &&
          other.runId == this.runId &&
          other.unitKey == this.unitKey &&
          other.family == this.family &&
          other.versionBefore == this.versionBefore &&
          other.versionAfter == this.versionAfter &&
          other.state == this.state &&
          other.attempts == this.attempts &&
          other.reasonRaw == this.reasonRaw &&
          other.note == this.note &&
          other.updatedAt == this.updatedAt &&
          other.syncedAt == this.syncedAt);
}

class OtaRunUnitsCompanion extends UpdateCompanion<OtaRunUnit> {
  final Value<String> runId;
  final Value<String> unitKey;
  final Value<String> family;
  final Value<String> versionBefore;
  final Value<String> versionAfter;
  final Value<String> state;
  final Value<int> attempts;
  final Value<int> reasonRaw;
  final Value<String?> note;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> syncedAt;
  final Value<int> rowid;
  const OtaRunUnitsCompanion({
    this.runId = const Value.absent(),
    this.unitKey = const Value.absent(),
    this.family = const Value.absent(),
    this.versionBefore = const Value.absent(),
    this.versionAfter = const Value.absent(),
    this.state = const Value.absent(),
    this.attempts = const Value.absent(),
    this.reasonRaw = const Value.absent(),
    this.note = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OtaRunUnitsCompanion.insert({
    required String runId,
    required String unitKey,
    required String family,
    required String versionBefore,
    required String versionAfter,
    required String state,
    required int attempts,
    required int reasonRaw,
    this.note = const Value.absent(),
    required DateTime updatedAt,
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : runId = Value(runId),
        unitKey = Value(unitKey),
        family = Value(family),
        versionBefore = Value(versionBefore),
        versionAfter = Value(versionAfter),
        state = Value(state),
        attempts = Value(attempts),
        reasonRaw = Value(reasonRaw),
        updatedAt = Value(updatedAt);
  static Insertable<OtaRunUnit> custom({
    Expression<String>? runId,
    Expression<String>? unitKey,
    Expression<String>? family,
    Expression<String>? versionBefore,
    Expression<String>? versionAfter,
    Expression<String>? state,
    Expression<int>? attempts,
    Expression<int>? reasonRaw,
    Expression<String>? note,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? syncedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (runId != null) 'run_id': runId,
      if (unitKey != null) 'unit_key': unitKey,
      if (family != null) 'family': family,
      if (versionBefore != null) 'version_before': versionBefore,
      if (versionAfter != null) 'version_after': versionAfter,
      if (state != null) 'state': state,
      if (attempts != null) 'attempts': attempts,
      if (reasonRaw != null) 'reason_raw': reasonRaw,
      if (note != null) 'note': note,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OtaRunUnitsCompanion copyWith(
      {Value<String>? runId,
      Value<String>? unitKey,
      Value<String>? family,
      Value<String>? versionBefore,
      Value<String>? versionAfter,
      Value<String>? state,
      Value<int>? attempts,
      Value<int>? reasonRaw,
      Value<String?>? note,
      Value<DateTime>? updatedAt,
      Value<DateTime?>? syncedAt,
      Value<int>? rowid}) {
    return OtaRunUnitsCompanion(
      runId: runId ?? this.runId,
      unitKey: unitKey ?? this.unitKey,
      family: family ?? this.family,
      versionBefore: versionBefore ?? this.versionBefore,
      versionAfter: versionAfter ?? this.versionAfter,
      state: state ?? this.state,
      attempts: attempts ?? this.attempts,
      reasonRaw: reasonRaw ?? this.reasonRaw,
      note: note ?? this.note,
      updatedAt: updatedAt ?? this.updatedAt,
      syncedAt: syncedAt ?? this.syncedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (runId.present) {
      map['run_id'] = Variable<String>(runId.value);
    }
    if (unitKey.present) {
      map['unit_key'] = Variable<String>(unitKey.value);
    }
    if (family.present) {
      map['family'] = Variable<String>(family.value);
    }
    if (versionBefore.present) {
      map['version_before'] = Variable<String>(versionBefore.value);
    }
    if (versionAfter.present) {
      map['version_after'] = Variable<String>(versionAfter.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (reasonRaw.present) {
      map['reason_raw'] = Variable<int>(reasonRaw.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OtaRunUnitsCompanion(')
          ..write('runId: $runId, ')
          ..write('unitKey: $unitKey, ')
          ..write('family: $family, ')
          ..write('versionBefore: $versionBefore, ')
          ..write('versionAfter: $versionAfter, ')
          ..write('state: $state, ')
          ..write('attempts: $attempts, ')
          ..write('reasonRaw: $reasonRaw, ')
          ..write('note: $note, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SystemTestsTable extends SystemTests
    with TableInfo<$SystemTestsTable, SystemTest> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SystemTestsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _testIdMeta = const VerificationMeta('testId');
  @override
  late final GeneratedColumn<String> testId = GeneratedColumn<String>(
      'test_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _startedAtMeta =
      const VerificationMeta('startedAt');
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
      'started_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _endedAtMeta =
      const VerificationMeta('endedAt');
  @override
  late final GeneratedColumn<DateTime> endedAt = GeneratedColumn<DateTime>(
      'ended_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _startedByMeta =
      const VerificationMeta('startedBy');
  @override
  late final GeneratedColumn<String> startedBy = GeneratedColumn<String>(
      'started_by', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _verdictMeta =
      const VerificationMeta('verdict');
  @override
  late final GeneratedColumn<String> verdict = GeneratedColumn<String>(
      'verdict', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _runJsonMeta =
      const VerificationMeta('runJson');
  @override
  late final GeneratedColumn<String> runJson = GeneratedColumn<String>(
      'run_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [testId, startedAt, endedAt, startedBy, verdict, runJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'system_tests';
  @override
  VerificationContext validateIntegrity(Insertable<SystemTest> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('test_id')) {
      context.handle(_testIdMeta,
          testId.isAcceptableOrUnknown(data['test_id']!, _testIdMeta));
    } else if (isInserting) {
      context.missing(_testIdMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(_startedAtMeta,
          startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta));
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('ended_at')) {
      context.handle(_endedAtMeta,
          endedAt.isAcceptableOrUnknown(data['ended_at']!, _endedAtMeta));
    }
    if (data.containsKey('started_by')) {
      context.handle(_startedByMeta,
          startedBy.isAcceptableOrUnknown(data['started_by']!, _startedByMeta));
    }
    if (data.containsKey('verdict')) {
      context.handle(_verdictMeta,
          verdict.isAcceptableOrUnknown(data['verdict']!, _verdictMeta));
    } else if (isInserting) {
      context.missing(_verdictMeta);
    }
    if (data.containsKey('run_json')) {
      context.handle(_runJsonMeta,
          runJson.isAcceptableOrUnknown(data['run_json']!, _runJsonMeta));
    } else if (isInserting) {
      context.missing(_runJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {testId};
  @override
  SystemTest map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SystemTest(
      testId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}test_id'])!,
      startedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}started_at'])!,
      endedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}ended_at']),
      startedBy: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}started_by']),
      verdict: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}verdict'])!,
      runJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}run_json'])!,
    );
  }

  @override
  $SystemTestsTable createAlias(String alias) {
    return $SystemTestsTable(attachedDatabase, alias);
  }
}

class SystemTest extends DataClass implements Insertable<SystemTest> {
  final String testId;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// Who started it from a phone; null = the tablet itself.
  final String? startedBy;

  /// `SystemTestVerdict` name: 'running' | 'passed' | 'failed' | 'cancelled'.
  final String verdict;

  /// `SystemTestRun.toJson()`: the units with their outcomes.
  final String runJson;
  const SystemTest(
      {required this.testId,
      required this.startedAt,
      this.endedAt,
      this.startedBy,
      required this.verdict,
      required this.runJson});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['test_id'] = Variable<String>(testId);
    map['started_at'] = Variable<DateTime>(startedAt);
    if (!nullToAbsent || endedAt != null) {
      map['ended_at'] = Variable<DateTime>(endedAt);
    }
    if (!nullToAbsent || startedBy != null) {
      map['started_by'] = Variable<String>(startedBy);
    }
    map['verdict'] = Variable<String>(verdict);
    map['run_json'] = Variable<String>(runJson);
    return map;
  }

  SystemTestsCompanion toCompanion(bool nullToAbsent) {
    return SystemTestsCompanion(
      testId: Value(testId),
      startedAt: Value(startedAt),
      endedAt: endedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAt),
      startedBy: startedBy == null && nullToAbsent
          ? const Value.absent()
          : Value(startedBy),
      verdict: Value(verdict),
      runJson: Value(runJson),
    );
  }

  factory SystemTest.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SystemTest(
      testId: serializer.fromJson<String>(json['testId']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      endedAt: serializer.fromJson<DateTime?>(json['endedAt']),
      startedBy: serializer.fromJson<String?>(json['startedBy']),
      verdict: serializer.fromJson<String>(json['verdict']),
      runJson: serializer.fromJson<String>(json['runJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'testId': serializer.toJson<String>(testId),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'endedAt': serializer.toJson<DateTime?>(endedAt),
      'startedBy': serializer.toJson<String?>(startedBy),
      'verdict': serializer.toJson<String>(verdict),
      'runJson': serializer.toJson<String>(runJson),
    };
  }

  SystemTest copyWith(
          {String? testId,
          DateTime? startedAt,
          Value<DateTime?> endedAt = const Value.absent(),
          Value<String?> startedBy = const Value.absent(),
          String? verdict,
          String? runJson}) =>
      SystemTest(
        testId: testId ?? this.testId,
        startedAt: startedAt ?? this.startedAt,
        endedAt: endedAt.present ? endedAt.value : this.endedAt,
        startedBy: startedBy.present ? startedBy.value : this.startedBy,
        verdict: verdict ?? this.verdict,
        runJson: runJson ?? this.runJson,
      );
  SystemTest copyWithCompanion(SystemTestsCompanion data) {
    return SystemTest(
      testId: data.testId.present ? data.testId.value : this.testId,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      endedAt: data.endedAt.present ? data.endedAt.value : this.endedAt,
      startedBy: data.startedBy.present ? data.startedBy.value : this.startedBy,
      verdict: data.verdict.present ? data.verdict.value : this.verdict,
      runJson: data.runJson.present ? data.runJson.value : this.runJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SystemTest(')
          ..write('testId: $testId, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('startedBy: $startedBy, ')
          ..write('verdict: $verdict, ')
          ..write('runJson: $runJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(testId, startedAt, endedAt, startedBy, verdict, runJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SystemTest &&
          other.testId == this.testId &&
          other.startedAt == this.startedAt &&
          other.endedAt == this.endedAt &&
          other.startedBy == this.startedBy &&
          other.verdict == this.verdict &&
          other.runJson == this.runJson);
}

class SystemTestsCompanion extends UpdateCompanion<SystemTest> {
  final Value<String> testId;
  final Value<DateTime> startedAt;
  final Value<DateTime?> endedAt;
  final Value<String?> startedBy;
  final Value<String> verdict;
  final Value<String> runJson;
  final Value<int> rowid;
  const SystemTestsCompanion({
    this.testId = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.endedAt = const Value.absent(),
    this.startedBy = const Value.absent(),
    this.verdict = const Value.absent(),
    this.runJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SystemTestsCompanion.insert({
    required String testId,
    required DateTime startedAt,
    this.endedAt = const Value.absent(),
    this.startedBy = const Value.absent(),
    required String verdict,
    required String runJson,
    this.rowid = const Value.absent(),
  })  : testId = Value(testId),
        startedAt = Value(startedAt),
        verdict = Value(verdict),
        runJson = Value(runJson);
  static Insertable<SystemTest> custom({
    Expression<String>? testId,
    Expression<DateTime>? startedAt,
    Expression<DateTime>? endedAt,
    Expression<String>? startedBy,
    Expression<String>? verdict,
    Expression<String>? runJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (testId != null) 'test_id': testId,
      if (startedAt != null) 'started_at': startedAt,
      if (endedAt != null) 'ended_at': endedAt,
      if (startedBy != null) 'started_by': startedBy,
      if (verdict != null) 'verdict': verdict,
      if (runJson != null) 'run_json': runJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SystemTestsCompanion copyWith(
      {Value<String>? testId,
      Value<DateTime>? startedAt,
      Value<DateTime?>? endedAt,
      Value<String?>? startedBy,
      Value<String>? verdict,
      Value<String>? runJson,
      Value<int>? rowid}) {
    return SystemTestsCompanion(
      testId: testId ?? this.testId,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      startedBy: startedBy ?? this.startedBy,
      verdict: verdict ?? this.verdict,
      runJson: runJson ?? this.runJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (testId.present) {
      map['test_id'] = Variable<String>(testId.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (endedAt.present) {
      map['ended_at'] = Variable<DateTime>(endedAt.value);
    }
    if (startedBy.present) {
      map['started_by'] = Variable<String>(startedBy.value);
    }
    if (verdict.present) {
      map['verdict'] = Variable<String>(verdict.value);
    }
    if (runJson.present) {
      map['run_json'] = Variable<String>(runJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SystemTestsCompanion(')
          ..write('testId: $testId, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('startedBy: $startedBy, ')
          ..write('verdict: $verdict, ')
          ..write('runJson: $runJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeviceLabelsTable extends DeviceLabels
    with TableInfo<$DeviceLabelsTable, DeviceLabel> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeviceLabelsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<int> kind = GeneratedColumn<int>(
      'kind', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _labelIdMeta =
      const VerificationMeta('labelId');
  @override
  late final GeneratedColumn<int> labelId = GeneratedColumn<int>(
      'label_id', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
      'name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [kind, labelId, name];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'device_labels';
  @override
  VerificationContext validateIntegrity(Insertable<DeviceLabel> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('kind')) {
      context.handle(
          _kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('label_id')) {
      context.handle(_labelIdMeta,
          labelId.isAcceptableOrUnknown(data['label_id']!, _labelIdMeta));
    } else if (isInserting) {
      context.missing(_labelIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {kind, labelId};
  @override
  DeviceLabel map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceLabel(
      kind: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}kind'])!,
      labelId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}label_id'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name'])!,
    );
  }

  @override
  $DeviceLabelsTable createAlias(String alias) {
    return $DeviceLabelsTable(attachedDatabase, alias);
  }
}

class DeviceLabel extends DataClass implements Insertable<DeviceLabel> {
  final int kind;
  final int labelId;
  final String name;
  const DeviceLabel(
      {required this.kind, required this.labelId, required this.name});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['kind'] = Variable<int>(kind);
    map['label_id'] = Variable<int>(labelId);
    map['name'] = Variable<String>(name);
    return map;
  }

  DeviceLabelsCompanion toCompanion(bool nullToAbsent) {
    return DeviceLabelsCompanion(
      kind: Value(kind),
      labelId: Value(labelId),
      name: Value(name),
    );
  }

  factory DeviceLabel.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceLabel(
      kind: serializer.fromJson<int>(json['kind']),
      labelId: serializer.fromJson<int>(json['labelId']),
      name: serializer.fromJson<String>(json['name']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'kind': serializer.toJson<int>(kind),
      'labelId': serializer.toJson<int>(labelId),
      'name': serializer.toJson<String>(name),
    };
  }

  DeviceLabel copyWith({int? kind, int? labelId, String? name}) => DeviceLabel(
        kind: kind ?? this.kind,
        labelId: labelId ?? this.labelId,
        name: name ?? this.name,
      );
  DeviceLabel copyWithCompanion(DeviceLabelsCompanion data) {
    return DeviceLabel(
      kind: data.kind.present ? data.kind.value : this.kind,
      labelId: data.labelId.present ? data.labelId.value : this.labelId,
      name: data.name.present ? data.name.value : this.name,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceLabel(')
          ..write('kind: $kind, ')
          ..write('labelId: $labelId, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(kind, labelId, name);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceLabel &&
          other.kind == this.kind &&
          other.labelId == this.labelId &&
          other.name == this.name);
}

class DeviceLabelsCompanion extends UpdateCompanion<DeviceLabel> {
  final Value<int> kind;
  final Value<int> labelId;
  final Value<String> name;
  final Value<int> rowid;
  const DeviceLabelsCompanion({
    this.kind = const Value.absent(),
    this.labelId = const Value.absent(),
    this.name = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeviceLabelsCompanion.insert({
    required int kind,
    required int labelId,
    required String name,
    this.rowid = const Value.absent(),
  })  : kind = Value(kind),
        labelId = Value(labelId),
        name = Value(name);
  static Insertable<DeviceLabel> custom({
    Expression<int>? kind,
    Expression<int>? labelId,
    Expression<String>? name,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (kind != null) 'kind': kind,
      if (labelId != null) 'label_id': labelId,
      if (name != null) 'name': name,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeviceLabelsCompanion copyWith(
      {Value<int>? kind,
      Value<int>? labelId,
      Value<String>? name,
      Value<int>? rowid}) {
    return DeviceLabelsCompanion(
      kind: kind ?? this.kind,
      labelId: labelId ?? this.labelId,
      name: name ?? this.name,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (kind.present) {
      map['kind'] = Variable<int>(kind.value);
    }
    if (labelId.present) {
      map['label_id'] = Variable<int>(labelId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeviceLabelsCompanion(')
          ..write('kind: $kind, ')
          ..write('labelId: $labelId, ')
          ..write('name: $name, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeviceReadingsTable extends DeviceReadings
    with TableInfo<$DeviceReadingsTable, DeviceReading> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeviceReadingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _deviceMacMeta =
      const VerificationMeta('deviceMac');
  @override
  late final GeneratedColumn<String> deviceMac = GeneratedColumn<String>(
      'device_mac', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<DateTime> at = GeneratedColumn<DateTime>(
      'at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _tempTenthsMeta =
      const VerificationMeta('tempTenths');
  @override
  late final GeneratedColumn<int> tempTenths = GeneratedColumn<int>(
      'temp_tenths', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _humidityPctMeta =
      const VerificationMeta('humidityPct');
  @override
  late final GeneratedColumn<int> humidityPct = GeneratedColumn<int>(
      'humidity_pct', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns =>
      [id, deviceMac, at, tempTenths, humidityPct];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'device_readings';
  @override
  VerificationContext validateIntegrity(Insertable<DeviceReading> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('device_mac')) {
      context.handle(_deviceMacMeta,
          deviceMac.isAcceptableOrUnknown(data['device_mac']!, _deviceMacMeta));
    } else if (isInserting) {
      context.missing(_deviceMacMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('temp_tenths')) {
      context.handle(
          _tempTenthsMeta,
          tempTenths.isAcceptableOrUnknown(
              data['temp_tenths']!, _tempTenthsMeta));
    } else if (isInserting) {
      context.missing(_tempTenthsMeta);
    }
    if (data.containsKey('humidity_pct')) {
      context.handle(
          _humidityPctMeta,
          humidityPct.isAcceptableOrUnknown(
              data['humidity_pct']!, _humidityPctMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DeviceReading map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceReading(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      deviceMac: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_mac'])!,
      at: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}at'])!,
      tempTenths: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}temp_tenths'])!,
      humidityPct: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}humidity_pct']),
    );
  }

  @override
  $DeviceReadingsTable createAlias(String alias) {
    return $DeviceReadingsTable(attachedDatabase, alias);
  }
}

class DeviceReading extends DataClass implements Insertable<DeviceReading> {
  final int id;
  final String deviceMac;

  /// When the tablet received the frame (UTC).
  final DateTime at;
  final int tempTenths;
  final int? humidityPct;
  const DeviceReading(
      {required this.id,
      required this.deviceMac,
      required this.at,
      required this.tempTenths,
      this.humidityPct});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['device_mac'] = Variable<String>(deviceMac);
    map['at'] = Variable<DateTime>(at);
    map['temp_tenths'] = Variable<int>(tempTenths);
    if (!nullToAbsent || humidityPct != null) {
      map['humidity_pct'] = Variable<int>(humidityPct);
    }
    return map;
  }

  DeviceReadingsCompanion toCompanion(bool nullToAbsent) {
    return DeviceReadingsCompanion(
      id: Value(id),
      deviceMac: Value(deviceMac),
      at: Value(at),
      tempTenths: Value(tempTenths),
      humidityPct: humidityPct == null && nullToAbsent
          ? const Value.absent()
          : Value(humidityPct),
    );
  }

  factory DeviceReading.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceReading(
      id: serializer.fromJson<int>(json['id']),
      deviceMac: serializer.fromJson<String>(json['deviceMac']),
      at: serializer.fromJson<DateTime>(json['at']),
      tempTenths: serializer.fromJson<int>(json['tempTenths']),
      humidityPct: serializer.fromJson<int?>(json['humidityPct']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'deviceMac': serializer.toJson<String>(deviceMac),
      'at': serializer.toJson<DateTime>(at),
      'tempTenths': serializer.toJson<int>(tempTenths),
      'humidityPct': serializer.toJson<int?>(humidityPct),
    };
  }

  DeviceReading copyWith(
          {int? id,
          String? deviceMac,
          DateTime? at,
          int? tempTenths,
          Value<int?> humidityPct = const Value.absent()}) =>
      DeviceReading(
        id: id ?? this.id,
        deviceMac: deviceMac ?? this.deviceMac,
        at: at ?? this.at,
        tempTenths: tempTenths ?? this.tempTenths,
        humidityPct: humidityPct.present ? humidityPct.value : this.humidityPct,
      );
  DeviceReading copyWithCompanion(DeviceReadingsCompanion data) {
    return DeviceReading(
      id: data.id.present ? data.id.value : this.id,
      deviceMac: data.deviceMac.present ? data.deviceMac.value : this.deviceMac,
      at: data.at.present ? data.at.value : this.at,
      tempTenths:
          data.tempTenths.present ? data.tempTenths.value : this.tempTenths,
      humidityPct:
          data.humidityPct.present ? data.humidityPct.value : this.humidityPct,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceReading(')
          ..write('id: $id, ')
          ..write('deviceMac: $deviceMac, ')
          ..write('at: $at, ')
          ..write('tempTenths: $tempTenths, ')
          ..write('humidityPct: $humidityPct')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, deviceMac, at, tempTenths, humidityPct);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceReading &&
          other.id == this.id &&
          other.deviceMac == this.deviceMac &&
          other.at == this.at &&
          other.tempTenths == this.tempTenths &&
          other.humidityPct == this.humidityPct);
}

class DeviceReadingsCompanion extends UpdateCompanion<DeviceReading> {
  final Value<int> id;
  final Value<String> deviceMac;
  final Value<DateTime> at;
  final Value<int> tempTenths;
  final Value<int?> humidityPct;
  const DeviceReadingsCompanion({
    this.id = const Value.absent(),
    this.deviceMac = const Value.absent(),
    this.at = const Value.absent(),
    this.tempTenths = const Value.absent(),
    this.humidityPct = const Value.absent(),
  });
  DeviceReadingsCompanion.insert({
    this.id = const Value.absent(),
    required String deviceMac,
    required DateTime at,
    required int tempTenths,
    this.humidityPct = const Value.absent(),
  })  : deviceMac = Value(deviceMac),
        at = Value(at),
        tempTenths = Value(tempTenths);
  static Insertable<DeviceReading> custom({
    Expression<int>? id,
    Expression<String>? deviceMac,
    Expression<DateTime>? at,
    Expression<int>? tempTenths,
    Expression<int>? humidityPct,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (deviceMac != null) 'device_mac': deviceMac,
      if (at != null) 'at': at,
      if (tempTenths != null) 'temp_tenths': tempTenths,
      if (humidityPct != null) 'humidity_pct': humidityPct,
    });
  }

  DeviceReadingsCompanion copyWith(
      {Value<int>? id,
      Value<String>? deviceMac,
      Value<DateTime>? at,
      Value<int>? tempTenths,
      Value<int?>? humidityPct}) {
    return DeviceReadingsCompanion(
      id: id ?? this.id,
      deviceMac: deviceMac ?? this.deviceMac,
      at: at ?? this.at,
      tempTenths: tempTenths ?? this.tempTenths,
      humidityPct: humidityPct ?? this.humidityPct,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (deviceMac.present) {
      map['device_mac'] = Variable<String>(deviceMac.value);
    }
    if (at.present) {
      map['at'] = Variable<DateTime>(at.value);
    }
    if (tempTenths.present) {
      map['temp_tenths'] = Variable<int>(tempTenths.value);
    }
    if (humidityPct.present) {
      map['humidity_pct'] = Variable<int>(humidityPct.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeviceReadingsCompanion(')
          ..write('id: $id, ')
          ..write('deviceMac: $deviceMac, ')
          ..write('at: $at, ')
          ..write('tempTenths: $tempTenths, ')
          ..write('humidityPct: $humidityPct')
          ..write(')'))
        .toString();
  }
}

class $SensorLimitsTable extends SensorLimits
    with TableInfo<$SensorLimitsTable, SensorLimit> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SensorLimitsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<int> scope = GeneratedColumn<int>(
      'scope', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _refMeta = const VerificationMeta('ref');
  @override
  late final GeneratedColumn<String> ref = GeneratedColumn<String>(
      'ref', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _flagsMeta = const VerificationMeta('flags');
  @override
  late final GeneratedColumn<int> flags = GeneratedColumn<int>(
      'flags', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _tMinTenthsMeta =
      const VerificationMeta('tMinTenths');
  @override
  late final GeneratedColumn<int> tMinTenths = GeneratedColumn<int>(
      't_min_tenths', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _tMaxTenthsMeta =
      const VerificationMeta('tMaxTenths');
  @override
  late final GeneratedColumn<int> tMaxTenths = GeneratedColumn<int>(
      't_max_tenths', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _hMinMeta = const VerificationMeta('hMin');
  @override
  late final GeneratedColumn<int> hMin = GeneratedColumn<int>(
      'h_min', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _hMaxMeta = const VerificationMeta('hMax');
  @override
  late final GeneratedColumn<int> hMax = GeneratedColumn<int>(
      'h_max', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [scope, ref, flags, tMinTenths, tMaxTenths, hMin, hMax];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sensor_limits';
  @override
  VerificationContext validateIntegrity(Insertable<SensorLimit> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(
          _scopeMeta, scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta));
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('ref')) {
      context.handle(
          _refMeta, ref.isAcceptableOrUnknown(data['ref']!, _refMeta));
    } else if (isInserting) {
      context.missing(_refMeta);
    }
    if (data.containsKey('flags')) {
      context.handle(
          _flagsMeta, flags.isAcceptableOrUnknown(data['flags']!, _flagsMeta));
    } else if (isInserting) {
      context.missing(_flagsMeta);
    }
    if (data.containsKey('t_min_tenths')) {
      context.handle(
          _tMinTenthsMeta,
          tMinTenths.isAcceptableOrUnknown(
              data['t_min_tenths']!, _tMinTenthsMeta));
    } else if (isInserting) {
      context.missing(_tMinTenthsMeta);
    }
    if (data.containsKey('t_max_tenths')) {
      context.handle(
          _tMaxTenthsMeta,
          tMaxTenths.isAcceptableOrUnknown(
              data['t_max_tenths']!, _tMaxTenthsMeta));
    } else if (isInserting) {
      context.missing(_tMaxTenthsMeta);
    }
    if (data.containsKey('h_min')) {
      context.handle(
          _hMinMeta, hMin.isAcceptableOrUnknown(data['h_min']!, _hMinMeta));
    } else if (isInserting) {
      context.missing(_hMinMeta);
    }
    if (data.containsKey('h_max')) {
      context.handle(
          _hMaxMeta, hMax.isAcceptableOrUnknown(data['h_max']!, _hMaxMeta));
    } else if (isInserting) {
      context.missing(_hMaxMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope, ref};
  @override
  SensorLimit map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SensorLimit(
      scope: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}scope'])!,
      ref: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}ref'])!,
      flags: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}flags'])!,
      tMinTenths: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}t_min_tenths'])!,
      tMaxTenths: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}t_max_tenths'])!,
      hMin: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}h_min'])!,
      hMax: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}h_max'])!,
    );
  }

  @override
  $SensorLimitsTable createAlias(String alias) {
    return $SensorLimitsTable(attachedDatabase, alias);
  }
}

class SensorLimit extends DataClass implements Insertable<SensorLimit> {
  /// SafrLimitScope wire value: 1 zone · 2 unit.
  final int scope;

  /// SCOPE zone: the zone's label id in decimal; SCOPE unit: the MAC.
  final String ref;

  /// FLAGS: bit 0 TEMP_ON · bit 1 HUM_ON.
  final int flags;
  final int tMinTenths;
  final int tMaxTenths;
  final int hMin;
  final int hMax;
  const SensorLimit(
      {required this.scope,
      required this.ref,
      required this.flags,
      required this.tMinTenths,
      required this.tMaxTenths,
      required this.hMin,
      required this.hMax});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<int>(scope);
    map['ref'] = Variable<String>(ref);
    map['flags'] = Variable<int>(flags);
    map['t_min_tenths'] = Variable<int>(tMinTenths);
    map['t_max_tenths'] = Variable<int>(tMaxTenths);
    map['h_min'] = Variable<int>(hMin);
    map['h_max'] = Variable<int>(hMax);
    return map;
  }

  SensorLimitsCompanion toCompanion(bool nullToAbsent) {
    return SensorLimitsCompanion(
      scope: Value(scope),
      ref: Value(ref),
      flags: Value(flags),
      tMinTenths: Value(tMinTenths),
      tMaxTenths: Value(tMaxTenths),
      hMin: Value(hMin),
      hMax: Value(hMax),
    );
  }

  factory SensorLimit.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SensorLimit(
      scope: serializer.fromJson<int>(json['scope']),
      ref: serializer.fromJson<String>(json['ref']),
      flags: serializer.fromJson<int>(json['flags']),
      tMinTenths: serializer.fromJson<int>(json['tMinTenths']),
      tMaxTenths: serializer.fromJson<int>(json['tMaxTenths']),
      hMin: serializer.fromJson<int>(json['hMin']),
      hMax: serializer.fromJson<int>(json['hMax']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<int>(scope),
      'ref': serializer.toJson<String>(ref),
      'flags': serializer.toJson<int>(flags),
      'tMinTenths': serializer.toJson<int>(tMinTenths),
      'tMaxTenths': serializer.toJson<int>(tMaxTenths),
      'hMin': serializer.toJson<int>(hMin),
      'hMax': serializer.toJson<int>(hMax),
    };
  }

  SensorLimit copyWith(
          {int? scope,
          String? ref,
          int? flags,
          int? tMinTenths,
          int? tMaxTenths,
          int? hMin,
          int? hMax}) =>
      SensorLimit(
        scope: scope ?? this.scope,
        ref: ref ?? this.ref,
        flags: flags ?? this.flags,
        tMinTenths: tMinTenths ?? this.tMinTenths,
        tMaxTenths: tMaxTenths ?? this.tMaxTenths,
        hMin: hMin ?? this.hMin,
        hMax: hMax ?? this.hMax,
      );
  SensorLimit copyWithCompanion(SensorLimitsCompanion data) {
    return SensorLimit(
      scope: data.scope.present ? data.scope.value : this.scope,
      ref: data.ref.present ? data.ref.value : this.ref,
      flags: data.flags.present ? data.flags.value : this.flags,
      tMinTenths:
          data.tMinTenths.present ? data.tMinTenths.value : this.tMinTenths,
      tMaxTenths:
          data.tMaxTenths.present ? data.tMaxTenths.value : this.tMaxTenths,
      hMin: data.hMin.present ? data.hMin.value : this.hMin,
      hMax: data.hMax.present ? data.hMax.value : this.hMax,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SensorLimit(')
          ..write('scope: $scope, ')
          ..write('ref: $ref, ')
          ..write('flags: $flags, ')
          ..write('tMinTenths: $tMinTenths, ')
          ..write('tMaxTenths: $tMaxTenths, ')
          ..write('hMin: $hMin, ')
          ..write('hMax: $hMax')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(scope, ref, flags, tMinTenths, tMaxTenths, hMin, hMax);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SensorLimit &&
          other.scope == this.scope &&
          other.ref == this.ref &&
          other.flags == this.flags &&
          other.tMinTenths == this.tMinTenths &&
          other.tMaxTenths == this.tMaxTenths &&
          other.hMin == this.hMin &&
          other.hMax == this.hMax);
}

class SensorLimitsCompanion extends UpdateCompanion<SensorLimit> {
  final Value<int> scope;
  final Value<String> ref;
  final Value<int> flags;
  final Value<int> tMinTenths;
  final Value<int> tMaxTenths;
  final Value<int> hMin;
  final Value<int> hMax;
  final Value<int> rowid;
  const SensorLimitsCompanion({
    this.scope = const Value.absent(),
    this.ref = const Value.absent(),
    this.flags = const Value.absent(),
    this.tMinTenths = const Value.absent(),
    this.tMaxTenths = const Value.absent(),
    this.hMin = const Value.absent(),
    this.hMax = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SensorLimitsCompanion.insert({
    required int scope,
    required String ref,
    required int flags,
    required int tMinTenths,
    required int tMaxTenths,
    required int hMin,
    required int hMax,
    this.rowid = const Value.absent(),
  })  : scope = Value(scope),
        ref = Value(ref),
        flags = Value(flags),
        tMinTenths = Value(tMinTenths),
        tMaxTenths = Value(tMaxTenths),
        hMin = Value(hMin),
        hMax = Value(hMax);
  static Insertable<SensorLimit> custom({
    Expression<int>? scope,
    Expression<String>? ref,
    Expression<int>? flags,
    Expression<int>? tMinTenths,
    Expression<int>? tMaxTenths,
    Expression<int>? hMin,
    Expression<int>? hMax,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (ref != null) 'ref': ref,
      if (flags != null) 'flags': flags,
      if (tMinTenths != null) 't_min_tenths': tMinTenths,
      if (tMaxTenths != null) 't_max_tenths': tMaxTenths,
      if (hMin != null) 'h_min': hMin,
      if (hMax != null) 'h_max': hMax,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SensorLimitsCompanion copyWith(
      {Value<int>? scope,
      Value<String>? ref,
      Value<int>? flags,
      Value<int>? tMinTenths,
      Value<int>? tMaxTenths,
      Value<int>? hMin,
      Value<int>? hMax,
      Value<int>? rowid}) {
    return SensorLimitsCompanion(
      scope: scope ?? this.scope,
      ref: ref ?? this.ref,
      flags: flags ?? this.flags,
      tMinTenths: tMinTenths ?? this.tMinTenths,
      tMaxTenths: tMaxTenths ?? this.tMaxTenths,
      hMin: hMin ?? this.hMin,
      hMax: hMax ?? this.hMax,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<int>(scope.value);
    }
    if (ref.present) {
      map['ref'] = Variable<String>(ref.value);
    }
    if (flags.present) {
      map['flags'] = Variable<int>(flags.value);
    }
    if (tMinTenths.present) {
      map['t_min_tenths'] = Variable<int>(tMinTenths.value);
    }
    if (tMaxTenths.present) {
      map['t_max_tenths'] = Variable<int>(tMaxTenths.value);
    }
    if (hMin.present) {
      map['h_min'] = Variable<int>(hMin.value);
    }
    if (hMax.present) {
      map['h_max'] = Variable<int>(hMax.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SensorLimitsCompanion(')
          ..write('scope: $scope, ')
          ..write('ref: $ref, ')
          ..write('flags: $flags, ')
          ..write('tMinTenths: $tMinTenths, ')
          ..write('tMaxTenths: $tMaxTenths, ')
          ..write('hMin: $hMin, ')
          ..write('hMax: $hMax, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CauseRulesTable extends CauseRules
    with TableInfo<$CauseRulesTable, CauseRule> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CauseRulesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ruleIdMeta = const VerificationMeta('ruleId');
  @override
  late final GeneratedColumn<int> ruleId = GeneratedColumn<int>(
      'rule_id', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _recordMeta = const VerificationMeta('record');
  @override
  late final GeneratedColumn<Uint8List> record = GeneratedColumn<Uint8List>(
      'record', aliasedName, false,
      type: DriftSqlType.blob, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [ruleId, record];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cause_rules';
  @override
  VerificationContext validateIntegrity(Insertable<CauseRule> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('rule_id')) {
      context.handle(_ruleIdMeta,
          ruleId.isAcceptableOrUnknown(data['rule_id']!, _ruleIdMeta));
    }
    if (data.containsKey('record')) {
      context.handle(_recordMeta,
          record.isAcceptableOrUnknown(data['record']!, _recordMeta));
    } else if (isInserting) {
      context.missing(_recordMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ruleId};
  @override
  CauseRule map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CauseRule(
      ruleId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}rule_id'])!,
      record: attachedDatabase.typeMapping
          .read(DriftSqlType.blob, data['${effectivePrefix}record'])!,
    );
  }

  @override
  $CauseRulesTable createAlias(String alias) {
    return $CauseRulesTable(attachedDatabase, alias);
  }
}

class CauseRule extends DataClass implements Insertable<CauseRule> {
  final int ruleId;

  /// The RULE record, 68 bytes, exactly as the board sent it.
  final Uint8List record;
  const CauseRule({required this.ruleId, required this.record});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['rule_id'] = Variable<int>(ruleId);
    map['record'] = Variable<Uint8List>(record);
    return map;
  }

  CauseRulesCompanion toCompanion(bool nullToAbsent) {
    return CauseRulesCompanion(
      ruleId: Value(ruleId),
      record: Value(record),
    );
  }

  factory CauseRule.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CauseRule(
      ruleId: serializer.fromJson<int>(json['ruleId']),
      record: serializer.fromJson<Uint8List>(json['record']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ruleId': serializer.toJson<int>(ruleId),
      'record': serializer.toJson<Uint8List>(record),
    };
  }

  CauseRule copyWith({int? ruleId, Uint8List? record}) => CauseRule(
        ruleId: ruleId ?? this.ruleId,
        record: record ?? this.record,
      );
  CauseRule copyWithCompanion(CauseRulesCompanion data) {
    return CauseRule(
      ruleId: data.ruleId.present ? data.ruleId.value : this.ruleId,
      record: data.record.present ? data.record.value : this.record,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CauseRule(')
          ..write('ruleId: $ruleId, ')
          ..write('record: $record')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ruleId, $driftBlobEquality.hash(record));
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CauseRule &&
          other.ruleId == this.ruleId &&
          $driftBlobEquality.equals(other.record, this.record));
}

class CauseRulesCompanion extends UpdateCompanion<CauseRule> {
  final Value<int> ruleId;
  final Value<Uint8List> record;
  const CauseRulesCompanion({
    this.ruleId = const Value.absent(),
    this.record = const Value.absent(),
  });
  CauseRulesCompanion.insert({
    this.ruleId = const Value.absent(),
    required Uint8List record,
  }) : record = Value(record);
  static Insertable<CauseRule> custom({
    Expression<int>? ruleId,
    Expression<Uint8List>? record,
  }) {
    return RawValuesInsertable({
      if (ruleId != null) 'rule_id': ruleId,
      if (record != null) 'record': record,
    });
  }

  CauseRulesCompanion copyWith({Value<int>? ruleId, Value<Uint8List>? record}) {
    return CauseRulesCompanion(
      ruleId: ruleId ?? this.ruleId,
      record: record ?? this.record,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ruleId.present) {
      map['rule_id'] = Variable<int>(ruleId.value);
    }
    if (record.present) {
      map['record'] = Variable<Uint8List>(record.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CauseRulesCompanion(')
          ..write('ruleId: $ruleId, ')
          ..write('record: $record')
          ..write(')'))
        .toString();
  }
}

class $RuleActionsTable extends RuleActions
    with TableInfo<$RuleActionsTable, RuleAction> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RuleActionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _actionIdMeta =
      const VerificationMeta('actionId');
  @override
  late final GeneratedColumn<int> actionId = GeneratedColumn<int>(
      'action_id', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<int> kind = GeneratedColumn<int>(
      'kind', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<int> mode = GeneratedColumn<int>(
      'mode', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _durationSMeta =
      const VerificationMeta('durationS');
  @override
  late final GeneratedColumn<int> durationS = GeneratedColumn<int>(
      'duration_s', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
      'name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [actionId, kind, mode, durationS, name];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'rule_actions';
  @override
  VerificationContext validateIntegrity(Insertable<RuleAction> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('action_id')) {
      context.handle(_actionIdMeta,
          actionId.isAcceptableOrUnknown(data['action_id']!, _actionIdMeta));
    }
    if (data.containsKey('kind')) {
      context.handle(
          _kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
          _modeMeta, mode.isAcceptableOrUnknown(data['mode']!, _modeMeta));
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('duration_s')) {
      context.handle(_durationSMeta,
          durationS.isAcceptableOrUnknown(data['duration_s']!, _durationSMeta));
    } else if (isInserting) {
      context.missing(_durationSMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {actionId};
  @override
  RuleAction map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RuleAction(
      actionId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}action_id'])!,
      kind: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}kind'])!,
      mode: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}mode'])!,
      durationS: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}duration_s'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name'])!,
    );
  }

  @override
  $RuleActionsTable createAlias(String alias) {
    return $RuleActionsTable(attachedDatabase, alias);
  }
}

class RuleAction extends DataClass implements Insertable<RuleAction> {
  final int actionId;

  /// KIND: 1 sounder.
  final int kind;

  /// SOUND MODE: 2 alert · 3 chirp.
  final int mode;

  /// 0 = until the rearme, else seconds.
  final int durationS;
  final String name;
  const RuleAction(
      {required this.actionId,
      required this.kind,
      required this.mode,
      required this.durationS,
      required this.name});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['action_id'] = Variable<int>(actionId);
    map['kind'] = Variable<int>(kind);
    map['mode'] = Variable<int>(mode);
    map['duration_s'] = Variable<int>(durationS);
    map['name'] = Variable<String>(name);
    return map;
  }

  RuleActionsCompanion toCompanion(bool nullToAbsent) {
    return RuleActionsCompanion(
      actionId: Value(actionId),
      kind: Value(kind),
      mode: Value(mode),
      durationS: Value(durationS),
      name: Value(name),
    );
  }

  factory RuleAction.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RuleAction(
      actionId: serializer.fromJson<int>(json['actionId']),
      kind: serializer.fromJson<int>(json['kind']),
      mode: serializer.fromJson<int>(json['mode']),
      durationS: serializer.fromJson<int>(json['durationS']),
      name: serializer.fromJson<String>(json['name']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'actionId': serializer.toJson<int>(actionId),
      'kind': serializer.toJson<int>(kind),
      'mode': serializer.toJson<int>(mode),
      'durationS': serializer.toJson<int>(durationS),
      'name': serializer.toJson<String>(name),
    };
  }

  RuleAction copyWith(
          {int? actionId,
          int? kind,
          int? mode,
          int? durationS,
          String? name}) =>
      RuleAction(
        actionId: actionId ?? this.actionId,
        kind: kind ?? this.kind,
        mode: mode ?? this.mode,
        durationS: durationS ?? this.durationS,
        name: name ?? this.name,
      );
  RuleAction copyWithCompanion(RuleActionsCompanion data) {
    return RuleAction(
      actionId: data.actionId.present ? data.actionId.value : this.actionId,
      kind: data.kind.present ? data.kind.value : this.kind,
      mode: data.mode.present ? data.mode.value : this.mode,
      durationS: data.durationS.present ? data.durationS.value : this.durationS,
      name: data.name.present ? data.name.value : this.name,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RuleAction(')
          ..write('actionId: $actionId, ')
          ..write('kind: $kind, ')
          ..write('mode: $mode, ')
          ..write('durationS: $durationS, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(actionId, kind, mode, durationS, name);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RuleAction &&
          other.actionId == this.actionId &&
          other.kind == this.kind &&
          other.mode == this.mode &&
          other.durationS == this.durationS &&
          other.name == this.name);
}

class RuleActionsCompanion extends UpdateCompanion<RuleAction> {
  final Value<int> actionId;
  final Value<int> kind;
  final Value<int> mode;
  final Value<int> durationS;
  final Value<String> name;
  const RuleActionsCompanion({
    this.actionId = const Value.absent(),
    this.kind = const Value.absent(),
    this.mode = const Value.absent(),
    this.durationS = const Value.absent(),
    this.name = const Value.absent(),
  });
  RuleActionsCompanion.insert({
    this.actionId = const Value.absent(),
    required int kind,
    required int mode,
    required int durationS,
    required String name,
  })  : kind = Value(kind),
        mode = Value(mode),
        durationS = Value(durationS),
        name = Value(name);
  static Insertable<RuleAction> custom({
    Expression<int>? actionId,
    Expression<int>? kind,
    Expression<int>? mode,
    Expression<int>? durationS,
    Expression<String>? name,
  }) {
    return RawValuesInsertable({
      if (actionId != null) 'action_id': actionId,
      if (kind != null) 'kind': kind,
      if (mode != null) 'mode': mode,
      if (durationS != null) 'duration_s': durationS,
      if (name != null) 'name': name,
    });
  }

  RuleActionsCompanion copyWith(
      {Value<int>? actionId,
      Value<int>? kind,
      Value<int>? mode,
      Value<int>? durationS,
      Value<String>? name}) {
    return RuleActionsCompanion(
      actionId: actionId ?? this.actionId,
      kind: kind ?? this.kind,
      mode: mode ?? this.mode,
      durationS: durationS ?? this.durationS,
      name: name ?? this.name,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (actionId.present) {
      map['action_id'] = Variable<int>(actionId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<int>(kind.value);
    }
    if (mode.present) {
      map['mode'] = Variable<int>(mode.value);
    }
    if (durationS.present) {
      map['duration_s'] = Variable<int>(durationS.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RuleActionsCompanion(')
          ..write('actionId: $actionId, ')
          ..write('kind: $kind, ')
          ..write('mode: $mode, ')
          ..write('durationS: $durationS, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $SerialPacketsTable serialPackets = $SerialPacketsTable(this);
  late final $DeviceMetadataTable deviceMetadata = $DeviceMetadataTable(this);
  late final $AuditEventsTable auditEvents = $AuditEventsTable(this);
  late final $MeshDevicesTable meshDevices = $MeshDevicesTable(this);
  late final $DeviceEventsTable deviceEvents = $DeviceEventsTable(this);
  late final $OtaRunsTable otaRuns = $OtaRunsTable(this);
  late final $OtaRunUnitsTable otaRunUnits = $OtaRunUnitsTable(this);
  late final $SystemTestsTable systemTests = $SystemTestsTable(this);
  late final $DeviceLabelsTable deviceLabels = $DeviceLabelsTable(this);
  late final $DeviceReadingsTable deviceReadings = $DeviceReadingsTable(this);
  late final $SensorLimitsTable sensorLimits = $SensorLimitsTable(this);
  late final $CauseRulesTable causeRules = $CauseRulesTable(this);
  late final $RuleActionsTable ruleActions = $RuleActionsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        serialPackets,
        deviceMetadata,
        auditEvents,
        meshDevices,
        deviceEvents,
        otaRuns,
        otaRunUnits,
        systemTests,
        deviceLabels,
        deviceReadings,
        sensorLimits,
        causeRules,
        ruleActions
      ];
}

typedef $$SerialPacketsTableCreateCompanionBuilder = SerialPacketsCompanion
    Function({
  Value<int> id,
  required DateTime receivedAt,
  required String deviceId,
  required Uint8List rawBytes,
  required int byteLength,
  required String hexPreview,
});
typedef $$SerialPacketsTableUpdateCompanionBuilder = SerialPacketsCompanion
    Function({
  Value<int> id,
  Value<DateTime> receivedAt,
  Value<String> deviceId,
  Value<Uint8List> rawBytes,
  Value<int> byteLength,
  Value<String> hexPreview,
});

class $$SerialPacketsTableFilterComposer
    extends Composer<_$AppDatabase, $SerialPacketsTable> {
  $$SerialPacketsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get receivedAt => $composableBuilder(
      column: $table.receivedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get deviceId => $composableBuilder(
      column: $table.deviceId, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get rawBytes => $composableBuilder(
      column: $table.rawBytes, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get byteLength => $composableBuilder(
      column: $table.byteLength, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get hexPreview => $composableBuilder(
      column: $table.hexPreview, builder: (column) => ColumnFilters(column));
}

class $$SerialPacketsTableOrderingComposer
    extends Composer<_$AppDatabase, $SerialPacketsTable> {
  $$SerialPacketsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get receivedAt => $composableBuilder(
      column: $table.receivedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get deviceId => $composableBuilder(
      column: $table.deviceId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get rawBytes => $composableBuilder(
      column: $table.rawBytes, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get byteLength => $composableBuilder(
      column: $table.byteLength, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get hexPreview => $composableBuilder(
      column: $table.hexPreview, builder: (column) => ColumnOrderings(column));
}

class $$SerialPacketsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SerialPacketsTable> {
  $$SerialPacketsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get receivedAt => $composableBuilder(
      column: $table.receivedAt, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<Uint8List> get rawBytes =>
      $composableBuilder(column: $table.rawBytes, builder: (column) => column);

  GeneratedColumn<int> get byteLength => $composableBuilder(
      column: $table.byteLength, builder: (column) => column);

  GeneratedColumn<String> get hexPreview => $composableBuilder(
      column: $table.hexPreview, builder: (column) => column);
}

class $$SerialPacketsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $SerialPacketsTable,
    SerialPacket,
    $$SerialPacketsTableFilterComposer,
    $$SerialPacketsTableOrderingComposer,
    $$SerialPacketsTableAnnotationComposer,
    $$SerialPacketsTableCreateCompanionBuilder,
    $$SerialPacketsTableUpdateCompanionBuilder,
    (
      SerialPacket,
      BaseReferences<_$AppDatabase, $SerialPacketsTable, SerialPacket>
    ),
    SerialPacket,
    PrefetchHooks Function()> {
  $$SerialPacketsTableTableManager(_$AppDatabase db, $SerialPacketsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SerialPacketsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SerialPacketsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SerialPacketsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<DateTime> receivedAt = const Value.absent(),
            Value<String> deviceId = const Value.absent(),
            Value<Uint8List> rawBytes = const Value.absent(),
            Value<int> byteLength = const Value.absent(),
            Value<String> hexPreview = const Value.absent(),
          }) =>
              SerialPacketsCompanion(
            id: id,
            receivedAt: receivedAt,
            deviceId: deviceId,
            rawBytes: rawBytes,
            byteLength: byteLength,
            hexPreview: hexPreview,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required DateTime receivedAt,
            required String deviceId,
            required Uint8List rawBytes,
            required int byteLength,
            required String hexPreview,
          }) =>
              SerialPacketsCompanion.insert(
            id: id,
            receivedAt: receivedAt,
            deviceId: deviceId,
            rawBytes: rawBytes,
            byteLength: byteLength,
            hexPreview: hexPreview,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$SerialPacketsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $SerialPacketsTable,
    SerialPacket,
    $$SerialPacketsTableFilterComposer,
    $$SerialPacketsTableOrderingComposer,
    $$SerialPacketsTableAnnotationComposer,
    $$SerialPacketsTableCreateCompanionBuilder,
    $$SerialPacketsTableUpdateCompanionBuilder,
    (
      SerialPacket,
      BaseReferences<_$AppDatabase, $SerialPacketsTable, SerialPacket>
    ),
    SerialPacket,
    PrefetchHooks Function()>;
typedef $$DeviceMetadataTableCreateCompanionBuilder = DeviceMetadataCompanion
    Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$DeviceMetadataTableUpdateCompanionBuilder = DeviceMetadataCompanion
    Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$DeviceMetadataTableFilterComposer
    extends Composer<_$AppDatabase, $DeviceMetadataTable> {
  $$DeviceMetadataTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
      column: $table.key, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get value => $composableBuilder(
      column: $table.value, builder: (column) => ColumnFilters(column));
}

class $$DeviceMetadataTableOrderingComposer
    extends Composer<_$AppDatabase, $DeviceMetadataTable> {
  $$DeviceMetadataTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
      column: $table.key, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get value => $composableBuilder(
      column: $table.value, builder: (column) => ColumnOrderings(column));
}

class $$DeviceMetadataTableAnnotationComposer
    extends Composer<_$AppDatabase, $DeviceMetadataTable> {
  $$DeviceMetadataTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$DeviceMetadataTableTableManager extends RootTableManager<
    _$AppDatabase,
    $DeviceMetadataTable,
    DeviceMetadataData,
    $$DeviceMetadataTableFilterComposer,
    $$DeviceMetadataTableOrderingComposer,
    $$DeviceMetadataTableAnnotationComposer,
    $$DeviceMetadataTableCreateCompanionBuilder,
    $$DeviceMetadataTableUpdateCompanionBuilder,
    (
      DeviceMetadataData,
      BaseReferences<_$AppDatabase, $DeviceMetadataTable, DeviceMetadataData>
    ),
    DeviceMetadataData,
    PrefetchHooks Function()> {
  $$DeviceMetadataTableTableManager(
      _$AppDatabase db, $DeviceMetadataTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeviceMetadataTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeviceMetadataTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeviceMetadataTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              DeviceMetadataCompanion(
            key: key,
            value: value,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) =>
              DeviceMetadataCompanion.insert(
            key: key,
            value: value,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$DeviceMetadataTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $DeviceMetadataTable,
    DeviceMetadataData,
    $$DeviceMetadataTableFilterComposer,
    $$DeviceMetadataTableOrderingComposer,
    $$DeviceMetadataTableAnnotationComposer,
    $$DeviceMetadataTableCreateCompanionBuilder,
    $$DeviceMetadataTableUpdateCompanionBuilder,
    (
      DeviceMetadataData,
      BaseReferences<_$AppDatabase, $DeviceMetadataTable, DeviceMetadataData>
    ),
    DeviceMetadataData,
    PrefetchHooks Function()>;
typedef $$AuditEventsTableCreateCompanionBuilder = AuditEventsCompanion
    Function({
  Value<int> id,
  required DateTime at,
  required String actor,
  required String action,
  required String detail,
});
typedef $$AuditEventsTableUpdateCompanionBuilder = AuditEventsCompanion
    Function({
  Value<int> id,
  Value<DateTime> at,
  Value<String> actor,
  Value<String> action,
  Value<String> detail,
});

class $$AuditEventsTableFilterComposer
    extends Composer<_$AppDatabase, $AuditEventsTable> {
  $$AuditEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get at => $composableBuilder(
      column: $table.at, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get actor => $composableBuilder(
      column: $table.actor, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get action => $composableBuilder(
      column: $table.action, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get detail => $composableBuilder(
      column: $table.detail, builder: (column) => ColumnFilters(column));
}

class $$AuditEventsTableOrderingComposer
    extends Composer<_$AppDatabase, $AuditEventsTable> {
  $$AuditEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get at => $composableBuilder(
      column: $table.at, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get actor => $composableBuilder(
      column: $table.actor, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get action => $composableBuilder(
      column: $table.action, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get detail => $composableBuilder(
      column: $table.detail, builder: (column) => ColumnOrderings(column));
}

class $$AuditEventsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AuditEventsTable> {
  $$AuditEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<String> get actor =>
      $composableBuilder(column: $table.actor, builder: (column) => column);

  GeneratedColumn<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => column);

  GeneratedColumn<String> get detail =>
      $composableBuilder(column: $table.detail, builder: (column) => column);
}

class $$AuditEventsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $AuditEventsTable,
    AuditEvent,
    $$AuditEventsTableFilterComposer,
    $$AuditEventsTableOrderingComposer,
    $$AuditEventsTableAnnotationComposer,
    $$AuditEventsTableCreateCompanionBuilder,
    $$AuditEventsTableUpdateCompanionBuilder,
    (AuditEvent, BaseReferences<_$AppDatabase, $AuditEventsTable, AuditEvent>),
    AuditEvent,
    PrefetchHooks Function()> {
  $$AuditEventsTableTableManager(_$AppDatabase db, $AuditEventsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AuditEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AuditEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AuditEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<DateTime> at = const Value.absent(),
            Value<String> actor = const Value.absent(),
            Value<String> action = const Value.absent(),
            Value<String> detail = const Value.absent(),
          }) =>
              AuditEventsCompanion(
            id: id,
            at: at,
            actor: actor,
            action: action,
            detail: detail,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required DateTime at,
            required String actor,
            required String action,
            required String detail,
          }) =>
              AuditEventsCompanion.insert(
            id: id,
            at: at,
            actor: actor,
            action: action,
            detail: detail,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$AuditEventsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $AuditEventsTable,
    AuditEvent,
    $$AuditEventsTableFilterComposer,
    $$AuditEventsTableOrderingComposer,
    $$AuditEventsTableAnnotationComposer,
    $$AuditEventsTableCreateCompanionBuilder,
    $$AuditEventsTableUpdateCompanionBuilder,
    (AuditEvent, BaseReferences<_$AppDatabase, $AuditEventsTable, AuditEvent>),
    AuditEvent,
    PrefetchHooks Function()>;
typedef $$MeshDevicesTableCreateCompanionBuilder = MeshDevicesCompanion
    Function({
  required String mac,
  Value<int> role,
  Value<int> layer,
  Value<String?> parentMac,
  Value<int?> lastRssi,
  Value<int?> batteryPct,
  Value<int?> dlHeard,
  required DateTime firstSeenAt,
  required DateTime lastSeenAt,
  Value<DateTime?> lastHeartbeatAt,
  Value<int> lastBootCtr,
  Value<int> lastMsgCtr,
  Value<int> supervisionState,
  Value<String?> name,
  Value<int?> zoneId,
  Value<int?> addressId,
  Value<int> linkKind,
  Value<String?> registryState,
  Value<int> lastDevSeq,
  Value<int> alarmLatched,
  Value<DateTime?> alarmLatchedAt,
  Value<int?> alarmCode,
  Value<int?> alarmTempTenths,
  Value<int> sensorWet,
  Value<int?> caps,
  Value<int> limitWarnings,
  Value<int?> sounderMode,
  Value<int?> boardState,
  Value<int> boardFlags,
  Value<DateTime?> tableSyncedAt,
  Value<String?> parentCandidates,
  Value<int?> productCode,
  Value<int?> hwRev,
  Value<String?> fwVersion,
  Value<int> rowid,
});
typedef $$MeshDevicesTableUpdateCompanionBuilder = MeshDevicesCompanion
    Function({
  Value<String> mac,
  Value<int> role,
  Value<int> layer,
  Value<String?> parentMac,
  Value<int?> lastRssi,
  Value<int?> batteryPct,
  Value<int?> dlHeard,
  Value<DateTime> firstSeenAt,
  Value<DateTime> lastSeenAt,
  Value<DateTime?> lastHeartbeatAt,
  Value<int> lastBootCtr,
  Value<int> lastMsgCtr,
  Value<int> supervisionState,
  Value<String?> name,
  Value<int?> zoneId,
  Value<int?> addressId,
  Value<int> linkKind,
  Value<String?> registryState,
  Value<int> lastDevSeq,
  Value<int> alarmLatched,
  Value<DateTime?> alarmLatchedAt,
  Value<int?> alarmCode,
  Value<int?> alarmTempTenths,
  Value<int> sensorWet,
  Value<int?> caps,
  Value<int> limitWarnings,
  Value<int?> sounderMode,
  Value<int?> boardState,
  Value<int> boardFlags,
  Value<DateTime?> tableSyncedAt,
  Value<String?> parentCandidates,
  Value<int?> productCode,
  Value<int?> hwRev,
  Value<String?> fwVersion,
  Value<int> rowid,
});

class $$MeshDevicesTableFilterComposer
    extends Composer<_$AppDatabase, $MeshDevicesTable> {
  $$MeshDevicesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get mac => $composableBuilder(
      column: $table.mac, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get role => $composableBuilder(
      column: $table.role, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get layer => $composableBuilder(
      column: $table.layer, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get parentMac => $composableBuilder(
      column: $table.parentMac, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastRssi => $composableBuilder(
      column: $table.lastRssi, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get batteryPct => $composableBuilder(
      column: $table.batteryPct, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get dlHeard => $composableBuilder(
      column: $table.dlHeard, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get firstSeenAt => $composableBuilder(
      column: $table.firstSeenAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastSeenAt => $composableBuilder(
      column: $table.lastSeenAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastHeartbeatAt => $composableBuilder(
      column: $table.lastHeartbeatAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastBootCtr => $composableBuilder(
      column: $table.lastBootCtr, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastMsgCtr => $composableBuilder(
      column: $table.lastMsgCtr, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get supervisionState => $composableBuilder(
      column: $table.supervisionState,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get zoneId => $composableBuilder(
      column: $table.zoneId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get addressId => $composableBuilder(
      column: $table.addressId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get linkKind => $composableBuilder(
      column: $table.linkKind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get registryState => $composableBuilder(
      column: $table.registryState, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastDevSeq => $composableBuilder(
      column: $table.lastDevSeq, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get alarmLatched => $composableBuilder(
      column: $table.alarmLatched, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get alarmLatchedAt => $composableBuilder(
      column: $table.alarmLatchedAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get alarmCode => $composableBuilder(
      column: $table.alarmCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get alarmTempTenths => $composableBuilder(
      column: $table.alarmTempTenths,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get sensorWet => $composableBuilder(
      column: $table.sensorWet, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get caps => $composableBuilder(
      column: $table.caps, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get limitWarnings => $composableBuilder(
      column: $table.limitWarnings, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get sounderMode => $composableBuilder(
      column: $table.sounderMode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get boardState => $composableBuilder(
      column: $table.boardState, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get boardFlags => $composableBuilder(
      column: $table.boardFlags, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get tableSyncedAt => $composableBuilder(
      column: $table.tableSyncedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get parentCandidates => $composableBuilder(
      column: $table.parentCandidates,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get productCode => $composableBuilder(
      column: $table.productCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get hwRev => $composableBuilder(
      column: $table.hwRev, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get fwVersion => $composableBuilder(
      column: $table.fwVersion, builder: (column) => ColumnFilters(column));
}

class $$MeshDevicesTableOrderingComposer
    extends Composer<_$AppDatabase, $MeshDevicesTable> {
  $$MeshDevicesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get mac => $composableBuilder(
      column: $table.mac, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get role => $composableBuilder(
      column: $table.role, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get layer => $composableBuilder(
      column: $table.layer, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get parentMac => $composableBuilder(
      column: $table.parentMac, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastRssi => $composableBuilder(
      column: $table.lastRssi, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get batteryPct => $composableBuilder(
      column: $table.batteryPct, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get dlHeard => $composableBuilder(
      column: $table.dlHeard, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get firstSeenAt => $composableBuilder(
      column: $table.firstSeenAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastSeenAt => $composableBuilder(
      column: $table.lastSeenAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastHeartbeatAt => $composableBuilder(
      column: $table.lastHeartbeatAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastBootCtr => $composableBuilder(
      column: $table.lastBootCtr, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastMsgCtr => $composableBuilder(
      column: $table.lastMsgCtr, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get supervisionState => $composableBuilder(
      column: $table.supervisionState,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get zoneId => $composableBuilder(
      column: $table.zoneId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get addressId => $composableBuilder(
      column: $table.addressId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get linkKind => $composableBuilder(
      column: $table.linkKind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get registryState => $composableBuilder(
      column: $table.registryState,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastDevSeq => $composableBuilder(
      column: $table.lastDevSeq, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get alarmLatched => $composableBuilder(
      column: $table.alarmLatched,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get alarmLatchedAt => $composableBuilder(
      column: $table.alarmLatchedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get alarmCode => $composableBuilder(
      column: $table.alarmCode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get alarmTempTenths => $composableBuilder(
      column: $table.alarmTempTenths,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get sensorWet => $composableBuilder(
      column: $table.sensorWet, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get caps => $composableBuilder(
      column: $table.caps, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get limitWarnings => $composableBuilder(
      column: $table.limitWarnings,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get sounderMode => $composableBuilder(
      column: $table.sounderMode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get boardState => $composableBuilder(
      column: $table.boardState, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get boardFlags => $composableBuilder(
      column: $table.boardFlags, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get tableSyncedAt => $composableBuilder(
      column: $table.tableSyncedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get parentCandidates => $composableBuilder(
      column: $table.parentCandidates,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get productCode => $composableBuilder(
      column: $table.productCode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get hwRev => $composableBuilder(
      column: $table.hwRev, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get fwVersion => $composableBuilder(
      column: $table.fwVersion, builder: (column) => ColumnOrderings(column));
}

class $$MeshDevicesTableAnnotationComposer
    extends Composer<_$AppDatabase, $MeshDevicesTable> {
  $$MeshDevicesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get mac =>
      $composableBuilder(column: $table.mac, builder: (column) => column);

  GeneratedColumn<int> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<int> get layer =>
      $composableBuilder(column: $table.layer, builder: (column) => column);

  GeneratedColumn<String> get parentMac =>
      $composableBuilder(column: $table.parentMac, builder: (column) => column);

  GeneratedColumn<int> get lastRssi =>
      $composableBuilder(column: $table.lastRssi, builder: (column) => column);

  GeneratedColumn<int> get batteryPct => $composableBuilder(
      column: $table.batteryPct, builder: (column) => column);

  GeneratedColumn<int> get dlHeard =>
      $composableBuilder(column: $table.dlHeard, builder: (column) => column);

  GeneratedColumn<DateTime> get firstSeenAt => $composableBuilder(
      column: $table.firstSeenAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastSeenAt => $composableBuilder(
      column: $table.lastSeenAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastHeartbeatAt => $composableBuilder(
      column: $table.lastHeartbeatAt, builder: (column) => column);

  GeneratedColumn<int> get lastBootCtr => $composableBuilder(
      column: $table.lastBootCtr, builder: (column) => column);

  GeneratedColumn<int> get lastMsgCtr => $composableBuilder(
      column: $table.lastMsgCtr, builder: (column) => column);

  GeneratedColumn<int> get supervisionState => $composableBuilder(
      column: $table.supervisionState, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get zoneId =>
      $composableBuilder(column: $table.zoneId, builder: (column) => column);

  GeneratedColumn<int> get addressId =>
      $composableBuilder(column: $table.addressId, builder: (column) => column);

  GeneratedColumn<int> get linkKind =>
      $composableBuilder(column: $table.linkKind, builder: (column) => column);

  GeneratedColumn<String> get registryState => $composableBuilder(
      column: $table.registryState, builder: (column) => column);

  GeneratedColumn<int> get lastDevSeq => $composableBuilder(
      column: $table.lastDevSeq, builder: (column) => column);

  GeneratedColumn<int> get alarmLatched => $composableBuilder(
      column: $table.alarmLatched, builder: (column) => column);

  GeneratedColumn<DateTime> get alarmLatchedAt => $composableBuilder(
      column: $table.alarmLatchedAt, builder: (column) => column);

  GeneratedColumn<int> get alarmCode =>
      $composableBuilder(column: $table.alarmCode, builder: (column) => column);

  GeneratedColumn<int> get alarmTempTenths => $composableBuilder(
      column: $table.alarmTempTenths, builder: (column) => column);

  GeneratedColumn<int> get sensorWet =>
      $composableBuilder(column: $table.sensorWet, builder: (column) => column);

  GeneratedColumn<int> get caps =>
      $composableBuilder(column: $table.caps, builder: (column) => column);

  GeneratedColumn<int> get limitWarnings => $composableBuilder(
      column: $table.limitWarnings, builder: (column) => column);

  GeneratedColumn<int> get sounderMode => $composableBuilder(
      column: $table.sounderMode, builder: (column) => column);

  GeneratedColumn<int> get boardState => $composableBuilder(
      column: $table.boardState, builder: (column) => column);

  GeneratedColumn<int> get boardFlags => $composableBuilder(
      column: $table.boardFlags, builder: (column) => column);

  GeneratedColumn<DateTime> get tableSyncedAt => $composableBuilder(
      column: $table.tableSyncedAt, builder: (column) => column);

  GeneratedColumn<String> get parentCandidates => $composableBuilder(
      column: $table.parentCandidates, builder: (column) => column);

  GeneratedColumn<int> get productCode => $composableBuilder(
      column: $table.productCode, builder: (column) => column);

  GeneratedColumn<int> get hwRev =>
      $composableBuilder(column: $table.hwRev, builder: (column) => column);

  GeneratedColumn<String> get fwVersion =>
      $composableBuilder(column: $table.fwVersion, builder: (column) => column);
}

class $$MeshDevicesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $MeshDevicesTable,
    MeshDevice,
    $$MeshDevicesTableFilterComposer,
    $$MeshDevicesTableOrderingComposer,
    $$MeshDevicesTableAnnotationComposer,
    $$MeshDevicesTableCreateCompanionBuilder,
    $$MeshDevicesTableUpdateCompanionBuilder,
    (MeshDevice, BaseReferences<_$AppDatabase, $MeshDevicesTable, MeshDevice>),
    MeshDevice,
    PrefetchHooks Function()> {
  $$MeshDevicesTableTableManager(_$AppDatabase db, $MeshDevicesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MeshDevicesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MeshDevicesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MeshDevicesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> mac = const Value.absent(),
            Value<int> role = const Value.absent(),
            Value<int> layer = const Value.absent(),
            Value<String?> parentMac = const Value.absent(),
            Value<int?> lastRssi = const Value.absent(),
            Value<int?> batteryPct = const Value.absent(),
            Value<int?> dlHeard = const Value.absent(),
            Value<DateTime> firstSeenAt = const Value.absent(),
            Value<DateTime> lastSeenAt = const Value.absent(),
            Value<DateTime?> lastHeartbeatAt = const Value.absent(),
            Value<int> lastBootCtr = const Value.absent(),
            Value<int> lastMsgCtr = const Value.absent(),
            Value<int> supervisionState = const Value.absent(),
            Value<String?> name = const Value.absent(),
            Value<int?> zoneId = const Value.absent(),
            Value<int?> addressId = const Value.absent(),
            Value<int> linkKind = const Value.absent(),
            Value<String?> registryState = const Value.absent(),
            Value<int> lastDevSeq = const Value.absent(),
            Value<int> alarmLatched = const Value.absent(),
            Value<DateTime?> alarmLatchedAt = const Value.absent(),
            Value<int?> alarmCode = const Value.absent(),
            Value<int?> alarmTempTenths = const Value.absent(),
            Value<int> sensorWet = const Value.absent(),
            Value<int?> caps = const Value.absent(),
            Value<int> limitWarnings = const Value.absent(),
            Value<int?> sounderMode = const Value.absent(),
            Value<int?> boardState = const Value.absent(),
            Value<int> boardFlags = const Value.absent(),
            Value<DateTime?> tableSyncedAt = const Value.absent(),
            Value<String?> parentCandidates = const Value.absent(),
            Value<int?> productCode = const Value.absent(),
            Value<int?> hwRev = const Value.absent(),
            Value<String?> fwVersion = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MeshDevicesCompanion(
            mac: mac,
            role: role,
            layer: layer,
            parentMac: parentMac,
            lastRssi: lastRssi,
            batteryPct: batteryPct,
            dlHeard: dlHeard,
            firstSeenAt: firstSeenAt,
            lastSeenAt: lastSeenAt,
            lastHeartbeatAt: lastHeartbeatAt,
            lastBootCtr: lastBootCtr,
            lastMsgCtr: lastMsgCtr,
            supervisionState: supervisionState,
            name: name,
            zoneId: zoneId,
            addressId: addressId,
            linkKind: linkKind,
            registryState: registryState,
            lastDevSeq: lastDevSeq,
            alarmLatched: alarmLatched,
            alarmLatchedAt: alarmLatchedAt,
            alarmCode: alarmCode,
            alarmTempTenths: alarmTempTenths,
            sensorWet: sensorWet,
            caps: caps,
            limitWarnings: limitWarnings,
            sounderMode: sounderMode,
            boardState: boardState,
            boardFlags: boardFlags,
            tableSyncedAt: tableSyncedAt,
            parentCandidates: parentCandidates,
            productCode: productCode,
            hwRev: hwRev,
            fwVersion: fwVersion,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String mac,
            Value<int> role = const Value.absent(),
            Value<int> layer = const Value.absent(),
            Value<String?> parentMac = const Value.absent(),
            Value<int?> lastRssi = const Value.absent(),
            Value<int?> batteryPct = const Value.absent(),
            Value<int?> dlHeard = const Value.absent(),
            required DateTime firstSeenAt,
            required DateTime lastSeenAt,
            Value<DateTime?> lastHeartbeatAt = const Value.absent(),
            Value<int> lastBootCtr = const Value.absent(),
            Value<int> lastMsgCtr = const Value.absent(),
            Value<int> supervisionState = const Value.absent(),
            Value<String?> name = const Value.absent(),
            Value<int?> zoneId = const Value.absent(),
            Value<int?> addressId = const Value.absent(),
            Value<int> linkKind = const Value.absent(),
            Value<String?> registryState = const Value.absent(),
            Value<int> lastDevSeq = const Value.absent(),
            Value<int> alarmLatched = const Value.absent(),
            Value<DateTime?> alarmLatchedAt = const Value.absent(),
            Value<int?> alarmCode = const Value.absent(),
            Value<int?> alarmTempTenths = const Value.absent(),
            Value<int> sensorWet = const Value.absent(),
            Value<int?> caps = const Value.absent(),
            Value<int> limitWarnings = const Value.absent(),
            Value<int?> sounderMode = const Value.absent(),
            Value<int?> boardState = const Value.absent(),
            Value<int> boardFlags = const Value.absent(),
            Value<DateTime?> tableSyncedAt = const Value.absent(),
            Value<String?> parentCandidates = const Value.absent(),
            Value<int?> productCode = const Value.absent(),
            Value<int?> hwRev = const Value.absent(),
            Value<String?> fwVersion = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MeshDevicesCompanion.insert(
            mac: mac,
            role: role,
            layer: layer,
            parentMac: parentMac,
            lastRssi: lastRssi,
            batteryPct: batteryPct,
            dlHeard: dlHeard,
            firstSeenAt: firstSeenAt,
            lastSeenAt: lastSeenAt,
            lastHeartbeatAt: lastHeartbeatAt,
            lastBootCtr: lastBootCtr,
            lastMsgCtr: lastMsgCtr,
            supervisionState: supervisionState,
            name: name,
            zoneId: zoneId,
            addressId: addressId,
            linkKind: linkKind,
            registryState: registryState,
            lastDevSeq: lastDevSeq,
            alarmLatched: alarmLatched,
            alarmLatchedAt: alarmLatchedAt,
            alarmCode: alarmCode,
            alarmTempTenths: alarmTempTenths,
            sensorWet: sensorWet,
            caps: caps,
            limitWarnings: limitWarnings,
            sounderMode: sounderMode,
            boardState: boardState,
            boardFlags: boardFlags,
            tableSyncedAt: tableSyncedAt,
            parentCandidates: parentCandidates,
            productCode: productCode,
            hwRev: hwRev,
            fwVersion: fwVersion,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$MeshDevicesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $MeshDevicesTable,
    MeshDevice,
    $$MeshDevicesTableFilterComposer,
    $$MeshDevicesTableOrderingComposer,
    $$MeshDevicesTableAnnotationComposer,
    $$MeshDevicesTableCreateCompanionBuilder,
    $$MeshDevicesTableUpdateCompanionBuilder,
    (MeshDevice, BaseReferences<_$AppDatabase, $MeshDevicesTable, MeshDevice>),
    MeshDevice,
    PrefetchHooks Function()>;
typedef $$DeviceEventsTableCreateCompanionBuilder = DeviceEventsCompanion
    Function({
  Value<int> id,
  required DateTime receivedAt,
  required String deviceMac,
  required int msgType,
  Value<int?> eventType,
  Value<int?> eventCode,
  required int severity,
  required String detailJson,
  Value<int?> packetId,
  Value<String?> errorKind,
  Value<DateTime?> ackedAt,
  Value<int?> devSeq,
});
typedef $$DeviceEventsTableUpdateCompanionBuilder = DeviceEventsCompanion
    Function({
  Value<int> id,
  Value<DateTime> receivedAt,
  Value<String> deviceMac,
  Value<int> msgType,
  Value<int?> eventType,
  Value<int?> eventCode,
  Value<int> severity,
  Value<String> detailJson,
  Value<int?> packetId,
  Value<String?> errorKind,
  Value<DateTime?> ackedAt,
  Value<int?> devSeq,
});

class $$DeviceEventsTableFilterComposer
    extends Composer<_$AppDatabase, $DeviceEventsTable> {
  $$DeviceEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get receivedAt => $composableBuilder(
      column: $table.receivedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get deviceMac => $composableBuilder(
      column: $table.deviceMac, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get msgType => $composableBuilder(
      column: $table.msgType, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get eventType => $composableBuilder(
      column: $table.eventType, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get eventCode => $composableBuilder(
      column: $table.eventCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get severity => $composableBuilder(
      column: $table.severity, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get detailJson => $composableBuilder(
      column: $table.detailJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get packetId => $composableBuilder(
      column: $table.packetId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get errorKind => $composableBuilder(
      column: $table.errorKind, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get ackedAt => $composableBuilder(
      column: $table.ackedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get devSeq => $composableBuilder(
      column: $table.devSeq, builder: (column) => ColumnFilters(column));
}

class $$DeviceEventsTableOrderingComposer
    extends Composer<_$AppDatabase, $DeviceEventsTable> {
  $$DeviceEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get receivedAt => $composableBuilder(
      column: $table.receivedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get deviceMac => $composableBuilder(
      column: $table.deviceMac, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get msgType => $composableBuilder(
      column: $table.msgType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get eventType => $composableBuilder(
      column: $table.eventType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get eventCode => $composableBuilder(
      column: $table.eventCode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get severity => $composableBuilder(
      column: $table.severity, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get detailJson => $composableBuilder(
      column: $table.detailJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get packetId => $composableBuilder(
      column: $table.packetId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get errorKind => $composableBuilder(
      column: $table.errorKind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get ackedAt => $composableBuilder(
      column: $table.ackedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get devSeq => $composableBuilder(
      column: $table.devSeq, builder: (column) => ColumnOrderings(column));
}

class $$DeviceEventsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DeviceEventsTable> {
  $$DeviceEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get receivedAt => $composableBuilder(
      column: $table.receivedAt, builder: (column) => column);

  GeneratedColumn<String> get deviceMac =>
      $composableBuilder(column: $table.deviceMac, builder: (column) => column);

  GeneratedColumn<int> get msgType =>
      $composableBuilder(column: $table.msgType, builder: (column) => column);

  GeneratedColumn<int> get eventType =>
      $composableBuilder(column: $table.eventType, builder: (column) => column);

  GeneratedColumn<int> get eventCode =>
      $composableBuilder(column: $table.eventCode, builder: (column) => column);

  GeneratedColumn<int> get severity =>
      $composableBuilder(column: $table.severity, builder: (column) => column);

  GeneratedColumn<String> get detailJson => $composableBuilder(
      column: $table.detailJson, builder: (column) => column);

  GeneratedColumn<int> get packetId =>
      $composableBuilder(column: $table.packetId, builder: (column) => column);

  GeneratedColumn<String> get errorKind =>
      $composableBuilder(column: $table.errorKind, builder: (column) => column);

  GeneratedColumn<DateTime> get ackedAt =>
      $composableBuilder(column: $table.ackedAt, builder: (column) => column);

  GeneratedColumn<int> get devSeq =>
      $composableBuilder(column: $table.devSeq, builder: (column) => column);
}

class $$DeviceEventsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $DeviceEventsTable,
    DeviceEvent,
    $$DeviceEventsTableFilterComposer,
    $$DeviceEventsTableOrderingComposer,
    $$DeviceEventsTableAnnotationComposer,
    $$DeviceEventsTableCreateCompanionBuilder,
    $$DeviceEventsTableUpdateCompanionBuilder,
    (
      DeviceEvent,
      BaseReferences<_$AppDatabase, $DeviceEventsTable, DeviceEvent>
    ),
    DeviceEvent,
    PrefetchHooks Function()> {
  $$DeviceEventsTableTableManager(_$AppDatabase db, $DeviceEventsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeviceEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeviceEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeviceEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<DateTime> receivedAt = const Value.absent(),
            Value<String> deviceMac = const Value.absent(),
            Value<int> msgType = const Value.absent(),
            Value<int?> eventType = const Value.absent(),
            Value<int?> eventCode = const Value.absent(),
            Value<int> severity = const Value.absent(),
            Value<String> detailJson = const Value.absent(),
            Value<int?> packetId = const Value.absent(),
            Value<String?> errorKind = const Value.absent(),
            Value<DateTime?> ackedAt = const Value.absent(),
            Value<int?> devSeq = const Value.absent(),
          }) =>
              DeviceEventsCompanion(
            id: id,
            receivedAt: receivedAt,
            deviceMac: deviceMac,
            msgType: msgType,
            eventType: eventType,
            eventCode: eventCode,
            severity: severity,
            detailJson: detailJson,
            packetId: packetId,
            errorKind: errorKind,
            ackedAt: ackedAt,
            devSeq: devSeq,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required DateTime receivedAt,
            required String deviceMac,
            required int msgType,
            Value<int?> eventType = const Value.absent(),
            Value<int?> eventCode = const Value.absent(),
            required int severity,
            required String detailJson,
            Value<int?> packetId = const Value.absent(),
            Value<String?> errorKind = const Value.absent(),
            Value<DateTime?> ackedAt = const Value.absent(),
            Value<int?> devSeq = const Value.absent(),
          }) =>
              DeviceEventsCompanion.insert(
            id: id,
            receivedAt: receivedAt,
            deviceMac: deviceMac,
            msgType: msgType,
            eventType: eventType,
            eventCode: eventCode,
            severity: severity,
            detailJson: detailJson,
            packetId: packetId,
            errorKind: errorKind,
            ackedAt: ackedAt,
            devSeq: devSeq,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$DeviceEventsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $DeviceEventsTable,
    DeviceEvent,
    $$DeviceEventsTableFilterComposer,
    $$DeviceEventsTableOrderingComposer,
    $$DeviceEventsTableAnnotationComposer,
    $$DeviceEventsTableCreateCompanionBuilder,
    $$DeviceEventsTableUpdateCompanionBuilder,
    (
      DeviceEvent,
      BaseReferences<_$AppDatabase, $DeviceEventsTable, DeviceEvent>
    ),
    DeviceEvent,
    PrefetchHooks Function()>;
typedef $$OtaRunsTableCreateCompanionBuilder = OtaRunsCompanion Function({
  required String runId,
  required DateTime startedAt,
  Value<DateTime?> endedAt,
  required String startedBy,
  Value<String> source,
  Value<String?> publishedBy,
  required bool allPhases,
  required String target,
  required String families,
  Value<String?> outcome,
  Value<String?> message,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});
typedef $$OtaRunsTableUpdateCompanionBuilder = OtaRunsCompanion Function({
  Value<String> runId,
  Value<DateTime> startedAt,
  Value<DateTime?> endedAt,
  Value<String> startedBy,
  Value<String> source,
  Value<String?> publishedBy,
  Value<bool> allPhases,
  Value<String> target,
  Value<String> families,
  Value<String?> outcome,
  Value<String?> message,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});

class $$OtaRunsTableFilterComposer
    extends Composer<_$AppDatabase, $OtaRunsTable> {
  $$OtaRunsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get runId => $composableBuilder(
      column: $table.runId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
      column: $table.startedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get endedAt => $composableBuilder(
      column: $table.endedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get startedBy => $composableBuilder(
      column: $table.startedBy, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get source => $composableBuilder(
      column: $table.source, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get publishedBy => $composableBuilder(
      column: $table.publishedBy, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get allPhases => $composableBuilder(
      column: $table.allPhases, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get target => $composableBuilder(
      column: $table.target, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get families => $composableBuilder(
      column: $table.families, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get outcome => $composableBuilder(
      column: $table.outcome, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get message => $composableBuilder(
      column: $table.message, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnFilters(column));
}

class $$OtaRunsTableOrderingComposer
    extends Composer<_$AppDatabase, $OtaRunsTable> {
  $$OtaRunsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get runId => $composableBuilder(
      column: $table.runId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
      column: $table.startedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get endedAt => $composableBuilder(
      column: $table.endedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get startedBy => $composableBuilder(
      column: $table.startedBy, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get source => $composableBuilder(
      column: $table.source, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get publishedBy => $composableBuilder(
      column: $table.publishedBy, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get allPhases => $composableBuilder(
      column: $table.allPhases, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get target => $composableBuilder(
      column: $table.target, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get families => $composableBuilder(
      column: $table.families, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get outcome => $composableBuilder(
      column: $table.outcome, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get message => $composableBuilder(
      column: $table.message, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnOrderings(column));
}

class $$OtaRunsTableAnnotationComposer
    extends Composer<_$AppDatabase, $OtaRunsTable> {
  $$OtaRunsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get runId =>
      $composableBuilder(column: $table.runId, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get endedAt =>
      $composableBuilder(column: $table.endedAt, builder: (column) => column);

  GeneratedColumn<String> get startedBy =>
      $composableBuilder(column: $table.startedBy, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<String> get publishedBy => $composableBuilder(
      column: $table.publishedBy, builder: (column) => column);

  GeneratedColumn<bool> get allPhases =>
      $composableBuilder(column: $table.allPhases, builder: (column) => column);

  GeneratedColumn<String> get target =>
      $composableBuilder(column: $table.target, builder: (column) => column);

  GeneratedColumn<String> get families =>
      $composableBuilder(column: $table.families, builder: (column) => column);

  GeneratedColumn<String> get outcome =>
      $composableBuilder(column: $table.outcome, builder: (column) => column);

  GeneratedColumn<String> get message =>
      $composableBuilder(column: $table.message, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);
}

class $$OtaRunsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $OtaRunsTable,
    OtaRun,
    $$OtaRunsTableFilterComposer,
    $$OtaRunsTableOrderingComposer,
    $$OtaRunsTableAnnotationComposer,
    $$OtaRunsTableCreateCompanionBuilder,
    $$OtaRunsTableUpdateCompanionBuilder,
    (OtaRun, BaseReferences<_$AppDatabase, $OtaRunsTable, OtaRun>),
    OtaRun,
    PrefetchHooks Function()> {
  $$OtaRunsTableTableManager(_$AppDatabase db, $OtaRunsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OtaRunsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OtaRunsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OtaRunsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> runId = const Value.absent(),
            Value<DateTime> startedAt = const Value.absent(),
            Value<DateTime?> endedAt = const Value.absent(),
            Value<String> startedBy = const Value.absent(),
            Value<String> source = const Value.absent(),
            Value<String?> publishedBy = const Value.absent(),
            Value<bool> allPhases = const Value.absent(),
            Value<String> target = const Value.absent(),
            Value<String> families = const Value.absent(),
            Value<String?> outcome = const Value.absent(),
            Value<String?> message = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              OtaRunsCompanion(
            runId: runId,
            startedAt: startedAt,
            endedAt: endedAt,
            startedBy: startedBy,
            source: source,
            publishedBy: publishedBy,
            allPhases: allPhases,
            target: target,
            families: families,
            outcome: outcome,
            message: message,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String runId,
            required DateTime startedAt,
            Value<DateTime?> endedAt = const Value.absent(),
            required String startedBy,
            Value<String> source = const Value.absent(),
            Value<String?> publishedBy = const Value.absent(),
            required bool allPhases,
            required String target,
            required String families,
            Value<String?> outcome = const Value.absent(),
            Value<String?> message = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              OtaRunsCompanion.insert(
            runId: runId,
            startedAt: startedAt,
            endedAt: endedAt,
            startedBy: startedBy,
            source: source,
            publishedBy: publishedBy,
            allPhases: allPhases,
            target: target,
            families: families,
            outcome: outcome,
            message: message,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$OtaRunsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $OtaRunsTable,
    OtaRun,
    $$OtaRunsTableFilterComposer,
    $$OtaRunsTableOrderingComposer,
    $$OtaRunsTableAnnotationComposer,
    $$OtaRunsTableCreateCompanionBuilder,
    $$OtaRunsTableUpdateCompanionBuilder,
    (OtaRun, BaseReferences<_$AppDatabase, $OtaRunsTable, OtaRun>),
    OtaRun,
    PrefetchHooks Function()>;
typedef $$OtaRunUnitsTableCreateCompanionBuilder = OtaRunUnitsCompanion
    Function({
  required String runId,
  required String unitKey,
  required String family,
  required String versionBefore,
  required String versionAfter,
  required String state,
  required int attempts,
  required int reasonRaw,
  Value<String?> note,
  required DateTime updatedAt,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});
typedef $$OtaRunUnitsTableUpdateCompanionBuilder = OtaRunUnitsCompanion
    Function({
  Value<String> runId,
  Value<String> unitKey,
  Value<String> family,
  Value<String> versionBefore,
  Value<String> versionAfter,
  Value<String> state,
  Value<int> attempts,
  Value<int> reasonRaw,
  Value<String?> note,
  Value<DateTime> updatedAt,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});

class $$OtaRunUnitsTableFilterComposer
    extends Composer<_$AppDatabase, $OtaRunUnitsTable> {
  $$OtaRunUnitsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get runId => $composableBuilder(
      column: $table.runId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get unitKey => $composableBuilder(
      column: $table.unitKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get family => $composableBuilder(
      column: $table.family, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get versionBefore => $composableBuilder(
      column: $table.versionBefore, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get versionAfter => $composableBuilder(
      column: $table.versionAfter, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get state => $composableBuilder(
      column: $table.state, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get attempts => $composableBuilder(
      column: $table.attempts, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get reasonRaw => $composableBuilder(
      column: $table.reasonRaw, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get note => $composableBuilder(
      column: $table.note, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnFilters(column));
}

class $$OtaRunUnitsTableOrderingComposer
    extends Composer<_$AppDatabase, $OtaRunUnitsTable> {
  $$OtaRunUnitsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get runId => $composableBuilder(
      column: $table.runId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get unitKey => $composableBuilder(
      column: $table.unitKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get family => $composableBuilder(
      column: $table.family, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get versionBefore => $composableBuilder(
      column: $table.versionBefore,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get versionAfter => $composableBuilder(
      column: $table.versionAfter,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get state => $composableBuilder(
      column: $table.state, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get attempts => $composableBuilder(
      column: $table.attempts, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get reasonRaw => $composableBuilder(
      column: $table.reasonRaw, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get note => $composableBuilder(
      column: $table.note, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnOrderings(column));
}

class $$OtaRunUnitsTableAnnotationComposer
    extends Composer<_$AppDatabase, $OtaRunUnitsTable> {
  $$OtaRunUnitsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get runId =>
      $composableBuilder(column: $table.runId, builder: (column) => column);

  GeneratedColumn<String> get unitKey =>
      $composableBuilder(column: $table.unitKey, builder: (column) => column);

  GeneratedColumn<String> get family =>
      $composableBuilder(column: $table.family, builder: (column) => column);

  GeneratedColumn<String> get versionBefore => $composableBuilder(
      column: $table.versionBefore, builder: (column) => column);

  GeneratedColumn<String> get versionAfter => $composableBuilder(
      column: $table.versionAfter, builder: (column) => column);

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<int> get reasonRaw =>
      $composableBuilder(column: $table.reasonRaw, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);
}

class $$OtaRunUnitsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $OtaRunUnitsTable,
    OtaRunUnit,
    $$OtaRunUnitsTableFilterComposer,
    $$OtaRunUnitsTableOrderingComposer,
    $$OtaRunUnitsTableAnnotationComposer,
    $$OtaRunUnitsTableCreateCompanionBuilder,
    $$OtaRunUnitsTableUpdateCompanionBuilder,
    (OtaRunUnit, BaseReferences<_$AppDatabase, $OtaRunUnitsTable, OtaRunUnit>),
    OtaRunUnit,
    PrefetchHooks Function()> {
  $$OtaRunUnitsTableTableManager(_$AppDatabase db, $OtaRunUnitsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OtaRunUnitsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OtaRunUnitsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OtaRunUnitsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> runId = const Value.absent(),
            Value<String> unitKey = const Value.absent(),
            Value<String> family = const Value.absent(),
            Value<String> versionBefore = const Value.absent(),
            Value<String> versionAfter = const Value.absent(),
            Value<String> state = const Value.absent(),
            Value<int> attempts = const Value.absent(),
            Value<int> reasonRaw = const Value.absent(),
            Value<String?> note = const Value.absent(),
            Value<DateTime> updatedAt = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              OtaRunUnitsCompanion(
            runId: runId,
            unitKey: unitKey,
            family: family,
            versionBefore: versionBefore,
            versionAfter: versionAfter,
            state: state,
            attempts: attempts,
            reasonRaw: reasonRaw,
            note: note,
            updatedAt: updatedAt,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String runId,
            required String unitKey,
            required String family,
            required String versionBefore,
            required String versionAfter,
            required String state,
            required int attempts,
            required int reasonRaw,
            Value<String?> note = const Value.absent(),
            required DateTime updatedAt,
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              OtaRunUnitsCompanion.insert(
            runId: runId,
            unitKey: unitKey,
            family: family,
            versionBefore: versionBefore,
            versionAfter: versionAfter,
            state: state,
            attempts: attempts,
            reasonRaw: reasonRaw,
            note: note,
            updatedAt: updatedAt,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$OtaRunUnitsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $OtaRunUnitsTable,
    OtaRunUnit,
    $$OtaRunUnitsTableFilterComposer,
    $$OtaRunUnitsTableOrderingComposer,
    $$OtaRunUnitsTableAnnotationComposer,
    $$OtaRunUnitsTableCreateCompanionBuilder,
    $$OtaRunUnitsTableUpdateCompanionBuilder,
    (OtaRunUnit, BaseReferences<_$AppDatabase, $OtaRunUnitsTable, OtaRunUnit>),
    OtaRunUnit,
    PrefetchHooks Function()>;
typedef $$SystemTestsTableCreateCompanionBuilder = SystemTestsCompanion
    Function({
  required String testId,
  required DateTime startedAt,
  Value<DateTime?> endedAt,
  Value<String?> startedBy,
  required String verdict,
  required String runJson,
  Value<int> rowid,
});
typedef $$SystemTestsTableUpdateCompanionBuilder = SystemTestsCompanion
    Function({
  Value<String> testId,
  Value<DateTime> startedAt,
  Value<DateTime?> endedAt,
  Value<String?> startedBy,
  Value<String> verdict,
  Value<String> runJson,
  Value<int> rowid,
});

class $$SystemTestsTableFilterComposer
    extends Composer<_$AppDatabase, $SystemTestsTable> {
  $$SystemTestsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get testId => $composableBuilder(
      column: $table.testId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
      column: $table.startedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get endedAt => $composableBuilder(
      column: $table.endedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get startedBy => $composableBuilder(
      column: $table.startedBy, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get verdict => $composableBuilder(
      column: $table.verdict, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get runJson => $composableBuilder(
      column: $table.runJson, builder: (column) => ColumnFilters(column));
}

class $$SystemTestsTableOrderingComposer
    extends Composer<_$AppDatabase, $SystemTestsTable> {
  $$SystemTestsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get testId => $composableBuilder(
      column: $table.testId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
      column: $table.startedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get endedAt => $composableBuilder(
      column: $table.endedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get startedBy => $composableBuilder(
      column: $table.startedBy, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get verdict => $composableBuilder(
      column: $table.verdict, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get runJson => $composableBuilder(
      column: $table.runJson, builder: (column) => ColumnOrderings(column));
}

class $$SystemTestsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SystemTestsTable> {
  $$SystemTestsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get testId =>
      $composableBuilder(column: $table.testId, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get endedAt =>
      $composableBuilder(column: $table.endedAt, builder: (column) => column);

  GeneratedColumn<String> get startedBy =>
      $composableBuilder(column: $table.startedBy, builder: (column) => column);

  GeneratedColumn<String> get verdict =>
      $composableBuilder(column: $table.verdict, builder: (column) => column);

  GeneratedColumn<String> get runJson =>
      $composableBuilder(column: $table.runJson, builder: (column) => column);
}

class $$SystemTestsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $SystemTestsTable,
    SystemTest,
    $$SystemTestsTableFilterComposer,
    $$SystemTestsTableOrderingComposer,
    $$SystemTestsTableAnnotationComposer,
    $$SystemTestsTableCreateCompanionBuilder,
    $$SystemTestsTableUpdateCompanionBuilder,
    (SystemTest, BaseReferences<_$AppDatabase, $SystemTestsTable, SystemTest>),
    SystemTest,
    PrefetchHooks Function()> {
  $$SystemTestsTableTableManager(_$AppDatabase db, $SystemTestsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SystemTestsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SystemTestsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SystemTestsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> testId = const Value.absent(),
            Value<DateTime> startedAt = const Value.absent(),
            Value<DateTime?> endedAt = const Value.absent(),
            Value<String?> startedBy = const Value.absent(),
            Value<String> verdict = const Value.absent(),
            Value<String> runJson = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SystemTestsCompanion(
            testId: testId,
            startedAt: startedAt,
            endedAt: endedAt,
            startedBy: startedBy,
            verdict: verdict,
            runJson: runJson,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String testId,
            required DateTime startedAt,
            Value<DateTime?> endedAt = const Value.absent(),
            Value<String?> startedBy = const Value.absent(),
            required String verdict,
            required String runJson,
            Value<int> rowid = const Value.absent(),
          }) =>
              SystemTestsCompanion.insert(
            testId: testId,
            startedAt: startedAt,
            endedAt: endedAt,
            startedBy: startedBy,
            verdict: verdict,
            runJson: runJson,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$SystemTestsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $SystemTestsTable,
    SystemTest,
    $$SystemTestsTableFilterComposer,
    $$SystemTestsTableOrderingComposer,
    $$SystemTestsTableAnnotationComposer,
    $$SystemTestsTableCreateCompanionBuilder,
    $$SystemTestsTableUpdateCompanionBuilder,
    (SystemTest, BaseReferences<_$AppDatabase, $SystemTestsTable, SystemTest>),
    SystemTest,
    PrefetchHooks Function()>;
typedef $$DeviceLabelsTableCreateCompanionBuilder = DeviceLabelsCompanion
    Function({
  required int kind,
  required int labelId,
  required String name,
  Value<int> rowid,
});
typedef $$DeviceLabelsTableUpdateCompanionBuilder = DeviceLabelsCompanion
    Function({
  Value<int> kind,
  Value<int> labelId,
  Value<String> name,
  Value<int> rowid,
});

class $$DeviceLabelsTableFilterComposer
    extends Composer<_$AppDatabase, $DeviceLabelsTable> {
  $$DeviceLabelsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get labelId => $composableBuilder(
      column: $table.labelId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));
}

class $$DeviceLabelsTableOrderingComposer
    extends Composer<_$AppDatabase, $DeviceLabelsTable> {
  $$DeviceLabelsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get labelId => $composableBuilder(
      column: $table.labelId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));
}

class $$DeviceLabelsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DeviceLabelsTable> {
  $$DeviceLabelsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get labelId =>
      $composableBuilder(column: $table.labelId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);
}

class $$DeviceLabelsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $DeviceLabelsTable,
    DeviceLabel,
    $$DeviceLabelsTableFilterComposer,
    $$DeviceLabelsTableOrderingComposer,
    $$DeviceLabelsTableAnnotationComposer,
    $$DeviceLabelsTableCreateCompanionBuilder,
    $$DeviceLabelsTableUpdateCompanionBuilder,
    (
      DeviceLabel,
      BaseReferences<_$AppDatabase, $DeviceLabelsTable, DeviceLabel>
    ),
    DeviceLabel,
    PrefetchHooks Function()> {
  $$DeviceLabelsTableTableManager(_$AppDatabase db, $DeviceLabelsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeviceLabelsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeviceLabelsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeviceLabelsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> kind = const Value.absent(),
            Value<int> labelId = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              DeviceLabelsCompanion(
            kind: kind,
            labelId: labelId,
            name: name,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required int kind,
            required int labelId,
            required String name,
            Value<int> rowid = const Value.absent(),
          }) =>
              DeviceLabelsCompanion.insert(
            kind: kind,
            labelId: labelId,
            name: name,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$DeviceLabelsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $DeviceLabelsTable,
    DeviceLabel,
    $$DeviceLabelsTableFilterComposer,
    $$DeviceLabelsTableOrderingComposer,
    $$DeviceLabelsTableAnnotationComposer,
    $$DeviceLabelsTableCreateCompanionBuilder,
    $$DeviceLabelsTableUpdateCompanionBuilder,
    (
      DeviceLabel,
      BaseReferences<_$AppDatabase, $DeviceLabelsTable, DeviceLabel>
    ),
    DeviceLabel,
    PrefetchHooks Function()>;
typedef $$DeviceReadingsTableCreateCompanionBuilder = DeviceReadingsCompanion
    Function({
  Value<int> id,
  required String deviceMac,
  required DateTime at,
  required int tempTenths,
  Value<int?> humidityPct,
});
typedef $$DeviceReadingsTableUpdateCompanionBuilder = DeviceReadingsCompanion
    Function({
  Value<int> id,
  Value<String> deviceMac,
  Value<DateTime> at,
  Value<int> tempTenths,
  Value<int?> humidityPct,
});

class $$DeviceReadingsTableFilterComposer
    extends Composer<_$AppDatabase, $DeviceReadingsTable> {
  $$DeviceReadingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get deviceMac => $composableBuilder(
      column: $table.deviceMac, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get at => $composableBuilder(
      column: $table.at, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get tempTenths => $composableBuilder(
      column: $table.tempTenths, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get humidityPct => $composableBuilder(
      column: $table.humidityPct, builder: (column) => ColumnFilters(column));
}

class $$DeviceReadingsTableOrderingComposer
    extends Composer<_$AppDatabase, $DeviceReadingsTable> {
  $$DeviceReadingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get deviceMac => $composableBuilder(
      column: $table.deviceMac, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get at => $composableBuilder(
      column: $table.at, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get tempTenths => $composableBuilder(
      column: $table.tempTenths, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get humidityPct => $composableBuilder(
      column: $table.humidityPct, builder: (column) => ColumnOrderings(column));
}

class $$DeviceReadingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DeviceReadingsTable> {
  $$DeviceReadingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get deviceMac =>
      $composableBuilder(column: $table.deviceMac, builder: (column) => column);

  GeneratedColumn<DateTime> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<int> get tempTenths => $composableBuilder(
      column: $table.tempTenths, builder: (column) => column);

  GeneratedColumn<int> get humidityPct => $composableBuilder(
      column: $table.humidityPct, builder: (column) => column);
}

class $$DeviceReadingsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $DeviceReadingsTable,
    DeviceReading,
    $$DeviceReadingsTableFilterComposer,
    $$DeviceReadingsTableOrderingComposer,
    $$DeviceReadingsTableAnnotationComposer,
    $$DeviceReadingsTableCreateCompanionBuilder,
    $$DeviceReadingsTableUpdateCompanionBuilder,
    (
      DeviceReading,
      BaseReferences<_$AppDatabase, $DeviceReadingsTable, DeviceReading>
    ),
    DeviceReading,
    PrefetchHooks Function()> {
  $$DeviceReadingsTableTableManager(
      _$AppDatabase db, $DeviceReadingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeviceReadingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeviceReadingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeviceReadingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> deviceMac = const Value.absent(),
            Value<DateTime> at = const Value.absent(),
            Value<int> tempTenths = const Value.absent(),
            Value<int?> humidityPct = const Value.absent(),
          }) =>
              DeviceReadingsCompanion(
            id: id,
            deviceMac: deviceMac,
            at: at,
            tempTenths: tempTenths,
            humidityPct: humidityPct,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String deviceMac,
            required DateTime at,
            required int tempTenths,
            Value<int?> humidityPct = const Value.absent(),
          }) =>
              DeviceReadingsCompanion.insert(
            id: id,
            deviceMac: deviceMac,
            at: at,
            tempTenths: tempTenths,
            humidityPct: humidityPct,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$DeviceReadingsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $DeviceReadingsTable,
    DeviceReading,
    $$DeviceReadingsTableFilterComposer,
    $$DeviceReadingsTableOrderingComposer,
    $$DeviceReadingsTableAnnotationComposer,
    $$DeviceReadingsTableCreateCompanionBuilder,
    $$DeviceReadingsTableUpdateCompanionBuilder,
    (
      DeviceReading,
      BaseReferences<_$AppDatabase, $DeviceReadingsTable, DeviceReading>
    ),
    DeviceReading,
    PrefetchHooks Function()>;
typedef $$SensorLimitsTableCreateCompanionBuilder = SensorLimitsCompanion
    Function({
  required int scope,
  required String ref,
  required int flags,
  required int tMinTenths,
  required int tMaxTenths,
  required int hMin,
  required int hMax,
  Value<int> rowid,
});
typedef $$SensorLimitsTableUpdateCompanionBuilder = SensorLimitsCompanion
    Function({
  Value<int> scope,
  Value<String> ref,
  Value<int> flags,
  Value<int> tMinTenths,
  Value<int> tMaxTenths,
  Value<int> hMin,
  Value<int> hMax,
  Value<int> rowid,
});

class $$SensorLimitsTableFilterComposer
    extends Composer<_$AppDatabase, $SensorLimitsTable> {
  $$SensorLimitsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get scope => $composableBuilder(
      column: $table.scope, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ref => $composableBuilder(
      column: $table.ref, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get flags => $composableBuilder(
      column: $table.flags, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get tMinTenths => $composableBuilder(
      column: $table.tMinTenths, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get tMaxTenths => $composableBuilder(
      column: $table.tMaxTenths, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get hMin => $composableBuilder(
      column: $table.hMin, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get hMax => $composableBuilder(
      column: $table.hMax, builder: (column) => ColumnFilters(column));
}

class $$SensorLimitsTableOrderingComposer
    extends Composer<_$AppDatabase, $SensorLimitsTable> {
  $$SensorLimitsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get scope => $composableBuilder(
      column: $table.scope, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ref => $composableBuilder(
      column: $table.ref, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get flags => $composableBuilder(
      column: $table.flags, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get tMinTenths => $composableBuilder(
      column: $table.tMinTenths, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get tMaxTenths => $composableBuilder(
      column: $table.tMaxTenths, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get hMin => $composableBuilder(
      column: $table.hMin, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get hMax => $composableBuilder(
      column: $table.hMax, builder: (column) => ColumnOrderings(column));
}

class $$SensorLimitsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SensorLimitsTable> {
  $$SensorLimitsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<String> get ref =>
      $composableBuilder(column: $table.ref, builder: (column) => column);

  GeneratedColumn<int> get flags =>
      $composableBuilder(column: $table.flags, builder: (column) => column);

  GeneratedColumn<int> get tMinTenths => $composableBuilder(
      column: $table.tMinTenths, builder: (column) => column);

  GeneratedColumn<int> get tMaxTenths => $composableBuilder(
      column: $table.tMaxTenths, builder: (column) => column);

  GeneratedColumn<int> get hMin =>
      $composableBuilder(column: $table.hMin, builder: (column) => column);

  GeneratedColumn<int> get hMax =>
      $composableBuilder(column: $table.hMax, builder: (column) => column);
}

class $$SensorLimitsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $SensorLimitsTable,
    SensorLimit,
    $$SensorLimitsTableFilterComposer,
    $$SensorLimitsTableOrderingComposer,
    $$SensorLimitsTableAnnotationComposer,
    $$SensorLimitsTableCreateCompanionBuilder,
    $$SensorLimitsTableUpdateCompanionBuilder,
    (
      SensorLimit,
      BaseReferences<_$AppDatabase, $SensorLimitsTable, SensorLimit>
    ),
    SensorLimit,
    PrefetchHooks Function()> {
  $$SensorLimitsTableTableManager(_$AppDatabase db, $SensorLimitsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SensorLimitsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SensorLimitsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SensorLimitsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> scope = const Value.absent(),
            Value<String> ref = const Value.absent(),
            Value<int> flags = const Value.absent(),
            Value<int> tMinTenths = const Value.absent(),
            Value<int> tMaxTenths = const Value.absent(),
            Value<int> hMin = const Value.absent(),
            Value<int> hMax = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SensorLimitsCompanion(
            scope: scope,
            ref: ref,
            flags: flags,
            tMinTenths: tMinTenths,
            tMaxTenths: tMaxTenths,
            hMin: hMin,
            hMax: hMax,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required int scope,
            required String ref,
            required int flags,
            required int tMinTenths,
            required int tMaxTenths,
            required int hMin,
            required int hMax,
            Value<int> rowid = const Value.absent(),
          }) =>
              SensorLimitsCompanion.insert(
            scope: scope,
            ref: ref,
            flags: flags,
            tMinTenths: tMinTenths,
            tMaxTenths: tMaxTenths,
            hMin: hMin,
            hMax: hMax,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$SensorLimitsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $SensorLimitsTable,
    SensorLimit,
    $$SensorLimitsTableFilterComposer,
    $$SensorLimitsTableOrderingComposer,
    $$SensorLimitsTableAnnotationComposer,
    $$SensorLimitsTableCreateCompanionBuilder,
    $$SensorLimitsTableUpdateCompanionBuilder,
    (
      SensorLimit,
      BaseReferences<_$AppDatabase, $SensorLimitsTable, SensorLimit>
    ),
    SensorLimit,
    PrefetchHooks Function()>;
typedef $$CauseRulesTableCreateCompanionBuilder = CauseRulesCompanion Function({
  Value<int> ruleId,
  required Uint8List record,
});
typedef $$CauseRulesTableUpdateCompanionBuilder = CauseRulesCompanion Function({
  Value<int> ruleId,
  Value<Uint8List> record,
});

class $$CauseRulesTableFilterComposer
    extends Composer<_$AppDatabase, $CauseRulesTable> {
  $$CauseRulesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get ruleId => $composableBuilder(
      column: $table.ruleId, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get record => $composableBuilder(
      column: $table.record, builder: (column) => ColumnFilters(column));
}

class $$CauseRulesTableOrderingComposer
    extends Composer<_$AppDatabase, $CauseRulesTable> {
  $$CauseRulesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get ruleId => $composableBuilder(
      column: $table.ruleId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get record => $composableBuilder(
      column: $table.record, builder: (column) => ColumnOrderings(column));
}

class $$CauseRulesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CauseRulesTable> {
  $$CauseRulesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get ruleId =>
      $composableBuilder(column: $table.ruleId, builder: (column) => column);

  GeneratedColumn<Uint8List> get record =>
      $composableBuilder(column: $table.record, builder: (column) => column);
}

class $$CauseRulesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $CauseRulesTable,
    CauseRule,
    $$CauseRulesTableFilterComposer,
    $$CauseRulesTableOrderingComposer,
    $$CauseRulesTableAnnotationComposer,
    $$CauseRulesTableCreateCompanionBuilder,
    $$CauseRulesTableUpdateCompanionBuilder,
    (CauseRule, BaseReferences<_$AppDatabase, $CauseRulesTable, CauseRule>),
    CauseRule,
    PrefetchHooks Function()> {
  $$CauseRulesTableTableManager(_$AppDatabase db, $CauseRulesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CauseRulesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CauseRulesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CauseRulesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> ruleId = const Value.absent(),
            Value<Uint8List> record = const Value.absent(),
          }) =>
              CauseRulesCompanion(
            ruleId: ruleId,
            record: record,
          ),
          createCompanionCallback: ({
            Value<int> ruleId = const Value.absent(),
            required Uint8List record,
          }) =>
              CauseRulesCompanion.insert(
            ruleId: ruleId,
            record: record,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$CauseRulesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $CauseRulesTable,
    CauseRule,
    $$CauseRulesTableFilterComposer,
    $$CauseRulesTableOrderingComposer,
    $$CauseRulesTableAnnotationComposer,
    $$CauseRulesTableCreateCompanionBuilder,
    $$CauseRulesTableUpdateCompanionBuilder,
    (CauseRule, BaseReferences<_$AppDatabase, $CauseRulesTable, CauseRule>),
    CauseRule,
    PrefetchHooks Function()>;
typedef $$RuleActionsTableCreateCompanionBuilder = RuleActionsCompanion
    Function({
  Value<int> actionId,
  required int kind,
  required int mode,
  required int durationS,
  required String name,
});
typedef $$RuleActionsTableUpdateCompanionBuilder = RuleActionsCompanion
    Function({
  Value<int> actionId,
  Value<int> kind,
  Value<int> mode,
  Value<int> durationS,
  Value<String> name,
});

class $$RuleActionsTableFilterComposer
    extends Composer<_$AppDatabase, $RuleActionsTable> {
  $$RuleActionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get actionId => $composableBuilder(
      column: $table.actionId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get mode => $composableBuilder(
      column: $table.mode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get durationS => $composableBuilder(
      column: $table.durationS, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));
}

class $$RuleActionsTableOrderingComposer
    extends Composer<_$AppDatabase, $RuleActionsTable> {
  $$RuleActionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get actionId => $composableBuilder(
      column: $table.actionId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get mode => $composableBuilder(
      column: $table.mode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get durationS => $composableBuilder(
      column: $table.durationS, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));
}

class $$RuleActionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RuleActionsTable> {
  $$RuleActionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get actionId =>
      $composableBuilder(column: $table.actionId, builder: (column) => column);

  GeneratedColumn<int> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<int> get durationS =>
      $composableBuilder(column: $table.durationS, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);
}

class $$RuleActionsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $RuleActionsTable,
    RuleAction,
    $$RuleActionsTableFilterComposer,
    $$RuleActionsTableOrderingComposer,
    $$RuleActionsTableAnnotationComposer,
    $$RuleActionsTableCreateCompanionBuilder,
    $$RuleActionsTableUpdateCompanionBuilder,
    (RuleAction, BaseReferences<_$AppDatabase, $RuleActionsTable, RuleAction>),
    RuleAction,
    PrefetchHooks Function()> {
  $$RuleActionsTableTableManager(_$AppDatabase db, $RuleActionsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RuleActionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RuleActionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RuleActionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> actionId = const Value.absent(),
            Value<int> kind = const Value.absent(),
            Value<int> mode = const Value.absent(),
            Value<int> durationS = const Value.absent(),
            Value<String> name = const Value.absent(),
          }) =>
              RuleActionsCompanion(
            actionId: actionId,
            kind: kind,
            mode: mode,
            durationS: durationS,
            name: name,
          ),
          createCompanionCallback: ({
            Value<int> actionId = const Value.absent(),
            required int kind,
            required int mode,
            required int durationS,
            required String name,
          }) =>
              RuleActionsCompanion.insert(
            actionId: actionId,
            kind: kind,
            mode: mode,
            durationS: durationS,
            name: name,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$RuleActionsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $RuleActionsTable,
    RuleAction,
    $$RuleActionsTableFilterComposer,
    $$RuleActionsTableOrderingComposer,
    $$RuleActionsTableAnnotationComposer,
    $$RuleActionsTableCreateCompanionBuilder,
    $$RuleActionsTableUpdateCompanionBuilder,
    (RuleAction, BaseReferences<_$AppDatabase, $RuleActionsTable, RuleAction>),
    RuleAction,
    PrefetchHooks Function()>;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$SerialPacketsTableTableManager get serialPackets =>
      $$SerialPacketsTableTableManager(_db, _db.serialPackets);
  $$DeviceMetadataTableTableManager get deviceMetadata =>
      $$DeviceMetadataTableTableManager(_db, _db.deviceMetadata);
  $$AuditEventsTableTableManager get auditEvents =>
      $$AuditEventsTableTableManager(_db, _db.auditEvents);
  $$MeshDevicesTableTableManager get meshDevices =>
      $$MeshDevicesTableTableManager(_db, _db.meshDevices);
  $$DeviceEventsTableTableManager get deviceEvents =>
      $$DeviceEventsTableTableManager(_db, _db.deviceEvents);
  $$OtaRunsTableTableManager get otaRuns =>
      $$OtaRunsTableTableManager(_db, _db.otaRuns);
  $$OtaRunUnitsTableTableManager get otaRunUnits =>
      $$OtaRunUnitsTableTableManager(_db, _db.otaRunUnits);
  $$SystemTestsTableTableManager get systemTests =>
      $$SystemTestsTableTableManager(_db, _db.systemTests);
  $$DeviceLabelsTableTableManager get deviceLabels =>
      $$DeviceLabelsTableTableManager(_db, _db.deviceLabels);
  $$DeviceReadingsTableTableManager get deviceReadings =>
      $$DeviceReadingsTableTableManager(_db, _db.deviceReadings);
  $$SensorLimitsTableTableManager get sensorLimits =>
      $$SensorLimitsTableTableManager(_db, _db.sensorLimits);
  $$CauseRulesTableTableManager get causeRules =>
      $$CauseRulesTableTableManager(_db, _db.causeRules);
  $$RuleActionsTableTableManager get ruleActions =>
      $$RuleActionsTableTableManager(_db, _db.ruleActions);
}
