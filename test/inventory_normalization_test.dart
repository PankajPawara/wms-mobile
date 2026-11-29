import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/database/app_database.dart';
import 'package:wms_mobile/features/settings/repositories/inventory_repository.dart';

void main() {
  group('Inventory location normalization', () {
    test('maps LOCATION NOT DEFINED, NOT DEFINED, empty, and null to NN', () {
      expect(InventoryRepository.normalizeLocation('LOCATION NOT DEFINED'), 'NN');
      expect(InventoryRepository.normalizeLocation('  location not defined '), 'NN');
      expect(InventoryRepository.normalizeLocation('NOT DEFINED'), 'NN');
      expect(InventoryRepository.normalizeLocation(''), 'NN');
      expect(InventoryRepository.normalizeLocation('   '), 'NN');
      expect(InventoryRepository.normalizeLocation(null), 'NN');
    });

    test('preserves and uppercases valid rack locations', () {
      expect(InventoryRepository.normalizeLocation('a-12-03'), 'A-12-03');
      expect(InventoryRepository.normalizeLocation(' R2-B4 '), 'R2-B4');
    });
  });

  group('Drift AppDatabase V7 schema', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('creates V2 tables, indexes, and drops legacy Orders/OrderItems tables', () async {
      // Force DB initialization by running a query
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
          .map((r) => r.read<String>('name'))
          .get();

      expect(tables, containsAll([
        'inventory',
        'inventory_metas',
        'scan_events',
        'scan_aggregates',
        'announcements',
        'attendance_self_records',
        'attendance_reminder_prefs',
        'parts_master',
      ]));
      expect(tables, isNot(contains('orders')));
      expect(tables, isNot(contains('order_items')));

      final indexes = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type='index'")
          .map((r) => r.read<String>('name'))
          .get();
      expect(indexes, containsAll([
        'idx_inv_barcode',
        'idx_inv_part_no',
        'idx_inv_location',
        'idx_scan_synced',
      ]));

      // Insert inventory with normalized location & verify lookup + metadata lineage
      await db.into(db.inventory).insert(
            InventoryCompanion.insert(
              partNo: '06439-MAK-003',
              barcode: '06439MAK003',
              description: const Value('PAD SET, FR BRAKE'),
              location: InventoryRepository.normalizeLocation('LOCATION NOT DEFINED'),
              version: 'v45',
            ),
          );
      await db.into(db.inventoryMetas).insert(
            InventoryMetasCompanion.insert(
              currentVersion: 'v45',
              totalProducts: 1,
              lastUpdated: '2026-11-28T12:00:00Z',
              originalFilename: const Value('TulsiSpare_v45.xlsx'),
              importId: const Value('imp-45'),
            ),
          );

      final item = await (db.select(db.inventory)..where((t) => t.barcode.equals('06439MAK003'))).getSingle();
      expect(item.location, 'NN');

      final meta = await db.select(db.inventoryMetas).getSingle();
      expect(meta.originalFilename, 'TulsiSpare_v45.xlsx');
      expect(meta.importId, 'imp-45');
    });

    test('migrates V7 SQLite database with announcements and attendance_self_records cleanly to V8', () async {
      final migratedDb = AppDatabase.forTesting(
        NativeDatabase.memory(
          setup: (rawDb) {
            rawDb.execute('''
              CREATE TABLE announcements (
                id TEXT NOT NULL PRIMARY KEY,
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'announcement',
                priority TEXT NOT NULL DEFAULT 'normal',
                is_pinned INTEGER NOT NULL DEFAULT 0,
                is_read INTEGER NOT NULL DEFAULT 0,
                publisher_name TEXT NOT NULL DEFAULT 'Admin',
                published_at TEXT NOT NULL
              );
            ''');
            rawDb.execute('''
              CREATE TABLE attendance_self_records (
                attendance_date TEXT NOT NULL PRIMARY KEY,
                self_status TEXT NOT NULL,
                note TEXT NOT NULL DEFAULT '',
                recorded_at TEXT NOT NULL,
                is_synced INTEGER NOT NULL DEFAULT 0
              );
            ''');
            rawDb.execute('''
              INSERT INTO announcements (id, title, body, category, priority, is_pinned, is_read, publisher_name, published_at)
              VALUES ('legacy-1', 'Old Notice', 'Keep me intact', 'notice', 'important', 1, 0, 'Admin', '2026-11-01T10:00:00Z');
            ''');
            rawDb.execute('''
              INSERT INTO attendance_self_records (attendance_date, self_status, note, recorded_at, is_synced)
              VALUES ('2026-11-22', 'weekly_off', 'Sunday off', '2026-11-22T09:00:00Z', 1);
            ''');
            rawDb.execute('PRAGMA user_version = 7;');
          },
        ),
      );
      addTearDown(migratedDb.close);

      final rows = await migratedDb.select(migratedDb.announcements).get();
      expect(rows.length, 1);
      expect(rows.first.id, 'legacy-1');
      expect(rows.first.title, 'Old Notice');
      expect(rows.first.category, 'notice');
      expect(rows.first.sourceType, 'communication');
      expect(rows.first.visibility, 'public');
      expect(rows.first.isRead, isFalse);

      final attRows = await migratedDb.select(migratedDb.attendanceSelfRecords).get();
      expect(attRows.length, 1);
      expect(attRows.first.selfStatus, 'weekly_off');
      expect(attRows.first.note, 'Sunday off');
    });
  });
}
