import 'package:drift/drift.dart';

// Table and column names are part of the operation format between devices
// (a row's JSON keys are its column names). Never rename them. No column has
// a default: every writer states every column.

@DataClassName('AccountRow')
class Accounts extends Table {
  @override
  String get tableName => 'account';
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get currency => text()();
  IntColumn get openingBalanceMinor => integer()();
  BoolColumn get inTotal => boolean()();
  BoolColumn get archived => boolean()();
  TextColumn get note => text()();
  IntColumn get sort => integer()();
  IntColumn get hlc => integer()();
  TextColumn get hlcBy => text()();
  BoolColumn get deleted => boolean()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CategoryRow')
class Categories extends Table {
  @override
  String get tableName => 'category';
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get colour => text()();
  BoolColumn get archived => boolean()();
  IntColumn get sort => integer()();
  IntColumn get hlc => integer()();
  TextColumn get hlcBy => text()();
  BoolColumn get deleted => boolean()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TxnRow')
@TableIndex(name: 'txn_date', columns: {#date})
@TableIndex(name: 'txn_account', columns: {#accountId})
@TableIndex(name: 'txn_name', columns: {#name})
class Txn extends Table {
  @override
  String get tableName => 'txn';
  TextColumn get id => text()();
  TextColumn get kind => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get name => text()();
  TextColumn get accountId => text()();
  TextColumn get toAccountId => text().nullable()();
  IntColumn get toAmountMinor => integer().nullable()();
  TextColumn get categoryId => text().nullable()();

  /// YYYY-MM-DD.
  TextColumn get date => text()();

  /// UTC milliseconds since 1970.
  IntColumn get createdAt => integer()();
  IntColumn get hlc => integer()();
  TextColumn get hlcBy => text()();
  BoolColumn get deleted => boolean()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Version 1 (schema version 2). The code is the row's identity; rate is
/// canonical decimal text (main-currency units per one unit), or empty when
/// none is typed in; main marks the main currency.
@DataClassName('CurrencyRow')
class Currencies extends Table {
  @override
  String get tableName => 'currency';
  TextColumn get code => text()();
  TextColumn get rate => text()();
  BoolColumn get main => boolean()();
  IntColumn get hlc => integer()();
  TextColumn get hlcBy => text()();
  BoolColumn get deleted => boolean()();
  @override
  Set<Column> get primaryKey => {code};
}

@DataClassName('DeviceRow')
class Devices extends Table {
  @override
  String get tableName => 'device';
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get platform => text()();
  IntColumn get hlc => integer()();
  TextColumn get hlcBy => text()();
  BoolColumn get deleted => boolean()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Local only: how far each device's log has been applied.
@DataClassName('SyncCursorRow')
class SyncCursors extends Table {
  @override
  String get tableName => 'sync_cursor';
  TextColumn get deviceId => text()();
  IntColumn get applied => integer()();
  IntColumn get lastSeen => integer().nullable()();
  @override
  Set<Column> get primaryKey => {deviceId};
}

/// Local only: changes waiting to be appended to this device's log.
@DataClassName('OutboxRow')
class Outbox extends Table {
  @override
  String get tableName => 'outbox';
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get ops => text()();
}

/// Local only.
@DataClassName('SettingRow')
class Settings extends Table {
  @override
  String get tableName => 'setting';
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column> get primaryKey => {key};
}
