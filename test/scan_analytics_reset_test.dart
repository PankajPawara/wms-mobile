import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/database/app_database.dart';
import 'package:wms_mobile/core/network/api_client.dart';
import 'package:wms_mobile/core/services/scan_analytics_service.dart';
import 'package:wms_mobile/core/storage/secure_storage.dart';

void main() {
  late AppDatabase db;
  late ScanAnalyticsService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = ScanAnalyticsService(db, ApiClient(SecureStorage()));
  });

  tearDown(() async {
    await db.close();
  });

  test('Today scans reset to 0 at IST midnight while keeping monthly and unique counts', () async {
    // Nov 29, 2026 23:55 IST == Nov 29 18:25 UTC
    final nov29Late = DateTime.utc(2026, 11, 29, 18, 25);
    await db.into(db.scanEvents).insert(
          ScanEventsCompanion.insert(
            idempotencyKey: 'k1',
            employeeId: 'TS1001',
            partNo: const Value('PART-001'),
            barcodeValue: 'BC1',
            scannedAt: nov29Late.toIso8601String(),
          ),
        );
    await db.into(db.scanEvents).insert(
          ScanEventsCompanion.insert(
            idempotencyKey: 'k2',
            employeeId: 'TS1001',
            partNo: const Value('PART-002'),
            barcodeValue: 'BC2',
            scannedAt: nov29Late.toIso8601String(),
          ),
        );

    final sameDaySnap = await service.getLocalStatsSnapshot(
      employeeId: 'TS1001',
      now: nov29Late,
    );
    expect(sameDaySnap.todayScans, 2);
    expect(sameDaySnap.monthlyScans, 2);
    expect(sameDaySnap.uniquePartsMonth, 2);
    expect(sameDaySnap.totalScans, 2);

    // Nov 30, 2026 00:05 IST == Nov 29 18:35 UTC (next day, same month)
    final nov30Early = DateTime.utc(2026, 11, 29, 18, 35);
    final nextDaySnap = await service.getLocalStatsSnapshot(
      employeeId: 'TS1001',
      now: nov30Early,
    );
    expect(nextDaySnap.todayScans, 0);
    expect(nextDaySnap.monthlyScans, 2);
    expect(nextDaySnap.uniquePartsMonth, 2);
    expect(nextDaySnap.totalScans, 2);
  });

  test('Monthly scan count and unique parts reset to 0 on the 1st of a new IST month', () async {
    // Nov 30, 2026 23:55 IST == Nov 30 18:25 UTC
    final nov30Late = DateTime.utc(2026, 11, 30, 18, 25);
    await db.into(db.scanEvents).insert(
          ScanEventsCompanion.insert(
            idempotencyKey: 'k3',
            employeeId: 'TS1001',
            partNo: const Value('PART-009'),
            barcodeValue: 'BC9',
            scannedAt: nov30Late.toIso8601String(),
          ),
        );

    // Dec 1, 2026 00:05 IST == Nov 30 18:35 UTC (new month)
    final dec1Early = DateTime.utc(2026, 11, 30, 18, 35);
    final newMonthSnap = await service.getLocalStatsSnapshot(
      employeeId: 'TS1001',
      now: dec1Early,
    );
    expect(newMonthSnap.todayScans, 0);
    expect(newMonthSnap.monthlyScans, 0);
    expect(newMonthSnap.uniquePartsMonth, 0);
    expect(newMonthSnap.totalScans, 1);
  });
}
