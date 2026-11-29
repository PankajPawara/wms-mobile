import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'app_database.g.dart';

class CurrentUsers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get mongoId => text()();
  TextColumn get employeeId => text()();
  TextColumn get name => text()();
  TextColumn get mobile => text()();
  TextColumn get email => text()();
  TextColumn get role => text()();
  TextColumn get token => text()();
  TextColumn get tokenExpiry => text()();
}

@TableIndex(name: 'idx_inv_barcode', columns: {#barcode})
@TableIndex(name: 'idx_inv_part_no', columns: {#partNo})
@TableIndex(name: 'idx_inv_location', columns: {#location})
class Inventory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get partNo => text().unique()();
  TextColumn get barcode => text()();
  TextColumn get description => text().nullable()();
  TextColumn get location => text()();
  RealColumn get price => real().withDefault(const Constant(0.0))();
  IntColumn get stock => integer().withDefault(const Constant(0))();
  TextColumn get version => text()();
}

class InventoryMetas extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get currentVersion => text()();
  IntColumn get totalProducts => integer()();
  TextColumn get lastUpdated => text()();
  TextColumn get originalFilename => text().withDefault(const Constant(''))();
  TextColumn get importId => text().withDefault(const Constant(''))();
  TextColumn get sourceLabel => text().withDefault(const Constant('Excel Upload'))();
}

class SyncQueues extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get createdAt => text()();
  TextColumn get lastTriedAt => text().nullable()();
}

class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

class PartsMaster extends Table {
  TextColumn get partNo => text()();
  TextColumn get barcode => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get location => text().nullable()();
  RealColumn get mrp => real().withDefault(const Constant(0.0))();
  IntColumn get packQty => integer().withDefault(const Constant(1))();
  IntColumn get stockQty => integer().withDefault(const Constant(0))();
  TextColumn get mfgMonth => text().nullable()();
  TextColumn get mfgYear => text().nullable()();
  TextColumn get source => text().withDefault(const Constant('memo_scan'))();
  TextColumn get lastSeenAt => text()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {partNo};
}

@TableIndex(name: 'idx_scan_synced', columns: {#isSynced, #scannedAt})
class ScanEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get idempotencyKey => text().unique()();
  TextColumn get employeeId => text()();
  TextColumn get partNo => text().nullable()();
  TextColumn get barcodeValue => text()();
  TextColumn get scannedAt => text()();
  TextColumn get lookupSource => text().withDefault(const Constant('local'))();
  TextColumn get resultStatus => text().withDefault(const Constant('found'))();
  TextColumn get inventoryVersion => text().withDefault(const Constant('v0'))();
  IntColumn get isSynced => integer().withDefault(const Constant(0))();
}

class ScanAggregates extends Table {
  TextColumn get periodKey => text()(); // 'all', 'month:YYYY-MM', 'day:YYYY-MM-DD'
  IntColumn get acceptedCount => integer().withDefault(const Constant(0))();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {periodKey};
}

class Announcements extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  TextColumn get category => text().withDefault(const Constant('announcement'))();
  TextColumn get priority => text().withDefault(const Constant('normal'))();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();
  TextColumn get publisherName => text().withDefault(const Constant('Admin'))();
  TextColumn get publishedAt => text()();
  TextColumn get sourceType => text().withDefault(const Constant('communication'))();
  TextColumn get visibility => text().withDefault(const Constant('public'))();
  TextColumn get recipientName => text().nullable()();
  TextColumn get expiresAt => text().nullable()();
  TextColumn get eventStartAt => text().nullable()();
  TextColumn get eventEndAt => text().nullable()();
  TextColumn get requestCode => text().nullable()();
  TextColumn get requestStatus => text().nullable()();
  TextColumn get requestType => text().nullable()();
  TextColumn get attendanceDate => text().nullable()();
  TextColumn get responsesJson => text().withDefault(const Constant('[]'))();
  TextColumn get metadataJson => text().withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {id};
}

class AttendanceSelfRecords extends Table {
  TextColumn get attendanceDate => text()(); // YYYY-MM-DD
  TextColumn get selfStatus => text()(); // present, absent, late, half_day, leave
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get recordedAt => text()();
  IntColumn get isSynced => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {attendanceDate};
}

class AttendanceReminderPrefs extends Table {
  IntColumn get id => integer()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))(); // Off by default
  IntColumn get hour => integer().withDefault(const Constant(9))();
  IntColumn get minute => integer().withDefault(const Constant(0))();
  TextColumn get repeatMode => text().withDefault(const Constant('working_days'))(); // working_days, selected_days, daily
  TextColumn get weekdaysCsv => text().withDefault(const Constant('1,2,3,4,5,6'))();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [
  CurrentUsers,
  Inventory,
  InventoryMetas,
  SyncQueues,
  AppSettings,
  PartsMaster,
  ScanEvents,
  ScanAggregates,
  Announcements,
  AttendanceSelfRecords,
  AttendanceReminderPrefs,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          if (from < 3) {
            await m.drop(inventory);
            await m.create(inventory);
          }
          if (from < 5) {
            await m.create(partsMaster);
          }
          if (from < 6) {
            await m.drop(inventory);
            await m.create(inventory);
            await customStatement('DELETE FROM inventory_metas');
          }
          if (from < 7) {
            // Retire legacy Orders & OrderItems tables completely
            await customStatement('DROP TABLE IF EXISTS order_items');
            await customStatement('DROP TABLE IF EXISTS orders');

            // Extend InventoryMetas with source filename & import lineage
            await m.addColumn(inventoryMetas, inventoryMetas.originalFilename);
            await m.addColumn(inventoryMetas, inventoryMetas.importId);
            await m.addColumn(inventoryMetas, inventoryMetas.sourceLabel);

            // Create V2 tables & indexes
            await m.create(scanEvents);
            await m.create(scanAggregates);
            await m.create(announcements);
            await m.create(attendanceSelfRecords);
            await m.create(attendanceReminderPrefs);

            await customStatement('CREATE INDEX IF NOT EXISTS idx_inv_barcode ON inventory (barcode)');
            await customStatement('CREATE INDEX IF NOT EXISTS idx_inv_part_no ON inventory (part_no)');
            await customStatement('CREATE INDEX IF NOT EXISTS idx_inv_location ON inventory (location)');
            await customStatement('CREATE INDEX IF NOT EXISTS idx_scan_synced ON scan_events (is_synced, scanned_at)');
          }
          if (from < 8) {
            await m.addColumn(announcements, announcements.sourceType);
            await m.addColumn(announcements, announcements.visibility);
            await m.addColumn(announcements, announcements.recipientName);
            await m.addColumn(announcements, announcements.expiresAt);
            await m.addColumn(announcements, announcements.eventStartAt);
            await m.addColumn(announcements, announcements.eventEndAt);
            await m.addColumn(announcements, announcements.requestCode);
            await m.addColumn(announcements, announcements.requestStatus);
            await m.addColumn(announcements, announcements.requestType);
            await m.addColumn(announcements, announcements.attendanceDate);
            await m.addColumn(announcements, announcements.responsesJson);
            await m.addColumn(announcements, announcements.metadataJson);
          }
        },
      );
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'wms.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});
