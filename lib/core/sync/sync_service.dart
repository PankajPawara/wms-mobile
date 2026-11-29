import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../database/app_database.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';

class SyncService {
  final AppDatabase _db;
  final ApiClient _api;
  bool _isSyncing = false;

  SyncService(this._db, this._api);

  bool get isSyncing => _isSyncing;

  Future<void> runSync() async {
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final connectivityResult = await Connectivity().checkConnectivity();
      if (connectivityResult.contains(ConnectivityResult.none)) {
        return;
      }

      final pendingItems = await (_db.select(_db.syncQueues)
            ..where((t) => t.status.equals('pending'))
            ..orderBy([(t) => OrderingTerm(expression: t.createdAt)]))
          .get();

      for (final item in pendingItems) {
        try {
          await _processQueueItem(item);
        } catch (_) {
          final retryCount = item.retryCount + 1;
          final newStatus = retryCount >= 10 ? 'failed' : 'pending';
          await (_db.update(_db.syncQueues)..where((t) => t.id.equals(item.id))).write(
            SyncQueuesCompanion(
              retryCount: Value(retryCount),
              status: Value(newStatus),
              lastTriedAt: Value(DateTime.now().toIso8601String()),
            ),
          );
        }
      }
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _processQueueItem(SyncQueue item) async {
    final payload = jsonDecode(item.payload) as Map<String, dynamic>;

    if (item.entityType == 'parts_master' && item.operation == 'BATCH_UPDATE') {
      await _api.post(
        ApiEndpoints.syncPartsMaster,
        data: {'parts': payload['parts']},
      );
    }

    await (_db.delete(_db.syncQueues)..where((t) => t.id.equals(item.id))).go();
  }
}

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  );
});
