import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';

class ScanStatsSnapshot {
  final int totalScans;
  final int todayScans;
  final int monthlyScans;
  final int uniquePartsMonth;
  final int pendingUploadCount;
  final List<ScanEvent> recentScans;
  final String dayKey;
  final String monthKey;

  const ScanStatsSnapshot({
    this.totalScans = 0,
    this.todayScans = 0,
    this.monthlyScans = 0,
    this.uniquePartsMonth = 0,
    this.pendingUploadCount = 0,
    this.recentScans = const [],
    this.dayKey = '',
    this.monthKey = '',
  });
}

/// Offline-first scan event logger & resilient background batch uploader.
/// Never blocks barcode lookup; increments local stats immediately and syncs
/// in bounded batches with exponential backoff + jitter.
class ScanAnalyticsService {
  final AppDatabase _db;
  final ApiClient _api;
  final VoidCallback? onStatsChanged;
  final _uuid = const Uuid();

  bool _syncing = false;
  int _consecutiveFailures = 0;
  DateTime? _nextAllowedSyncAt;

  ScanAnalyticsService(this._db, this._api, {this.onStatsChanged});

  /// Converts [dt] into IST (+05:30) wall-clock components.
  static DateTime toIst(DateTime dt) =>
      dt.toUtc().add(const Duration(hours: 5, minutes: 30));

  /// Formats [dt] as its IST calendar day key (`YYYY-MM-DD`).
  static String istDayKey(DateTime dt) {
    final ist = toIst(dt);
    return '${ist.year}-${ist.month.toString().padLeft(2, '0')}-${ist.day.toString().padLeft(2, '0')}';
  }

  /// Formats [dt] as its IST calendar month key (`YYYY-MM`).
  static String istMonthKey(DateTime dt) {
    final ist = toIst(dt);
    return '${ist.year}-${ist.month.toString().padLeft(2, '0')}';
  }

  /// Records one deliberate scan event locally and updates local aggregates.
  Future<void> recordScanEvent({
    required String employeeId,
    required String barcodeValue,
    String? partNo,
    String lookupSource = 'local',
    String resultStatus = 'found',
    String inventoryVersion = 'v0',
    DateTime? scannedAt,
  }) async {
    final now = scannedAt ?? DateTime.now();
    final utcIso = now.toUtc().toIso8601String();
    final key = _uuid.v4();
    final normalizedPart = partNo?.trim().toUpperCase();

    await _db.transaction(() async {
      await _db.into(_db.scanEvents).insert(
            ScanEventsCompanion.insert(
              idempotencyKey: key,
              employeeId: employeeId,
              partNo: Value(normalizedPart),
              barcodeValue: barcodeValue.trim(),
              scannedAt: utcIso,
              lookupSource: Value(lookupSource),
              resultStatus: Value(resultStatus),
              inventoryVersion: Value(inventoryVersion),
              isSynced: const Value(0),
            ),
          );

      // Increment accepted counters immediately only for found / offline_match
      if (resultStatus == 'found' || resultStatus == 'offline_match') {
        final dayKey = 'day:${istDayKey(now)}';
        final monthKey = 'month:${istMonthKey(now)}';

        for (final pk in ['all', monthKey, dayKey]) {
          final existing = await (_db.select(_db.scanAggregates)..where((t) => t.periodKey.equals(pk))).getSingleOrNull();
          await _db.into(_db.scanAggregates).insertOnConflictUpdate(
                ScanAggregatesCompanion(
                  periodKey: Value(pk),
                  acceptedCount: Value((existing?.acceptedCount ?? 0) + 1),
                  updatedAt: Value(utcIso),
                ),
              );
        }
      }
    });

    onStatsChanged?.call();

    // Trigger non-blocking background batch flush
    unawaited(flushPendingBatch());
  }

  /// Computes personal scan metrics directly from local SQLite (works offline).
  /// - [todayScans] counts only scans within the current IST day (`YYYY-MM-DD`),
  ///   naturally resetting to 0 on a new day.
  /// - [monthlyScans] and [uniquePartsMonth] count only scans within the current
  ///   IST month (`YYYY-MM`), naturally resetting to 0 at month end.
  Future<ScanStatsSnapshot> getLocalStatsSnapshot({
    String? employeeId,
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final dayPrefix = istDayKey(effectiveNow);
    final monthPrefix = istMonthKey(effectiveNow);

    final allEvents = await (_db.select(_db.scanEvents)
          ..orderBy([(t) => OrderingTerm.desc(t.scannedAt)]))
        .get();

    final filtered = employeeId == null
        ? allEvents
        : allEvents.where((e) => e.employeeId.toUpperCase() == employeeId.toUpperCase()).toList();

    final accepted = filtered.where((e) => e.resultStatus == 'found' || e.resultStatus == 'offline_match').toList();

    int todayCount = 0;
    int monthlyCount = 0;
    final uniquePartsMonth = <String>{};

    for (final ev in accepted) {
      final dt = DateTime.tryParse(ev.scannedAt);
      if (dt != null) {
        final evDay = istDayKey(dt);
        final evMonth = istMonthKey(dt);
        if (evDay == dayPrefix) todayCount++;
        if (evMonth == monthPrefix) {
          monthlyCount++;
          if (ev.partNo != null && ev.partNo!.isNotEmpty) {
            uniquePartsMonth.add(ev.partNo!);
          }
        }
      }
    }

    final pendingCount = filtered.where((e) => e.isSynced == 0).length;

    return ScanStatsSnapshot(
      totalScans: accepted.length,
      todayScans: todayCount,
      monthlyScans: monthlyCount,
      uniquePartsMonth: uniquePartsMonth.length,
      pendingUploadCount: pendingCount,
      recentScans: filtered.take(10).toList(),
      dayKey: dayPrefix,
      monthKey: monthPrefix,
    );
  }

  /// Flushes pending offline scan events in batches using exponential backoff + jitter.
  Future<void> flushPendingBatch() async {
    if (_syncing) return;
    if (_nextAllowedSyncAt != null && DateTime.now().isBefore(_nextAllowedSyncAt!)) {
      return;
    }

    _syncing = true;
    try {
      final conn = await Connectivity().checkConnectivity();
      if (conn.contains(ConnectivityResult.none)) return;

      final pending = await (_db.select(_db.scanEvents)
            ..where((t) => t.isSynced.equals(0))
            ..limit(100))
          .get();

      if (pending.isEmpty) {
        _consecutiveFailures = 0;
        return;
      }

      final payload = pending
          .map((e) => {
                'idempotency_key': e.idempotencyKey,
                'part_no': e.partNo,
                'barcode_value': e.barcodeValue,
                'scanned_at': e.scannedAt,
                'lookup_source': e.lookupSource,
                'result_status': e.resultStatus,
                'inventory_version': e.inventoryVersion,
              })
          .toList();

      await _api.post(ApiEndpoints.scanSync, data: {'events': payload});

      final ids = pending.map((e) => e.id).toList();
      await (_db.update(_db.scanEvents)..where((t) => t.id.isIn(ids))).write(
        const ScanEventsCompanion(isSynced: Value(1)),
      );

      _consecutiveFailures = 0;
      _nextAllowedSyncAt = null;
    } catch (e) {
      _consecutiveFailures++;
      final capSec = min(600, 15 * pow(2, min(_consecutiveFailures - 1, 5)).toInt());
      final jitterSec = Random().nextInt(15);
      _nextAllowedSyncAt = DateTime.now().add(Duration(seconds: capSec + jitterSec));
      if (kDebugMode) {
        debugPrint('[ScanAnalytics] batch sync deferred (${capSec + jitterSec}s): $e');
      }
    } finally {
      _syncing = false;
    }
  }
}

final scanStatsEpochProvider = StateProvider<int>((ref) => 0);

final scanAnalyticsServiceProvider = Provider<ScanAnalyticsService>((ref) {
  return ScanAnalyticsService(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    onStatsChanged: () {
      ref.read(scanStatsEpochProvider.notifier).state++;
    },
  );
});
