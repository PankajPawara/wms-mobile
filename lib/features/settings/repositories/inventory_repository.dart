import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

part 'inventory_repository.g.dart';

enum InventoryUpdateStatus {
  needsInitialSync,
  updateAvailable,
  upToDate,
  error,
}

class InventoryRepository {
  final AppDatabase _db;
  final ApiClient _api;

  InventoryRepository(this._db, this._api);

  /// Normalizes 'LOCATION NOT DEFINED' or empty strings to 'NN' (No Location).
  static String normalizeLocation(dynamic loc) {
    final trimmed = (loc?.toString() ?? '').trim().toUpperCase();
    if (trimmed.isEmpty || trimmed == 'LOCATION NOT DEFINED' || trimmed == 'NOT DEFINED') {
      return 'NN';
    }
    return trimmed;
  }

  Future<InventoryMeta?> getLocalMeta() async {
    return _db.select(_db.inventoryMetas).getSingleOrNull();
  }

  Future<InventoryUpdateStatus> checkUpdateStatus() async {
    try {
      final res = await _api.get(ApiEndpoints.inventoryVersion);
      final data = res['data'] as Map<String, dynamic>?;
      if (data == null) return InventoryUpdateStatus.error;

      final serverVersion = data['version'] as String? ?? 'v0';
      final localMeta = await _db.select(_db.inventoryMetas).getSingleOrNull();

      if (localMeta == null) {
        return InventoryUpdateStatus.needsInitialSync;
      } else if (localMeta.currentVersion != serverVersion) {
        return InventoryUpdateStatus.updateAvailable;
      } else {
        return InventoryUpdateStatus.upToDate;
      }
    } catch (_) {
      return InventoryUpdateStatus.error;
    }
  }

  /// Step 1 of two-step Admin Excel File Upload: validates & stages on server.
  Future<Map<String, dynamic>> validateExcelUpload(
    String filePath, {
    void Function(double)? onProgress,
  }) async {
    final fileName = filePath.split(RegExp(r'[\\/]')).last;
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath, filename: fileName),
    });
    final res = await _api.post(
      ApiEndpoints.inventoryImportValidate,
      data: formData,
      onSendProgress: (int sent, int total) {
        if (onProgress != null && total > 0) {
          onProgress(sent / total);
        }
      },
    );
    return (res['data'] as Map<String, dynamic>?) ?? {};
  }

  /// Step 2 of two-step Admin Excel File Upload: commits validated staging diff.
  Future<Map<String, dynamic>> confirmExcelUpload({
    required String importId,
    String mode = 'smart',
  }) async {
    final res = await _api.post(
      ApiEndpoints.inventoryImportConfirm,
      data: {'import_id': importId, 'mode': mode},
    );
    return (res['data'] as Map<String, dynamic>?) ?? {};
  }

  /// Legacy single-step wrapper (now runs full server staging + atomic commit).
  Future<bool> uploadInventoryExcel(String filePath, {void Function(double)? onProgress}) async {
    try {
      final fileName = filePath.split(RegExp(r'[\\/]')).last;
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(filePath, filename: fileName),
      });
      await _api.post(
        ApiEndpoints.inventoryImport,
        data: formData,
        onSendProgress: (int sent, int total) {
          if (onProgress != null && total > 0) {
            onProgress(sent / total);
          }
        },
      );
      return true;
    } catch (e) {
      if (kDebugMode) print('Excel upload error: $e');
      rethrow;
    }
  }

  /// Download inventory file from backend & apply atomically to local Drift DB.
  /// Previous catalog and filename remain intact if download or verification fails.
  Future<bool> syncInventory({
    bool force = false,
    bool skipCheck = false,
    void Function(double)? onProgress,
  }) async {
    try {
      String serverVersion = 'v0';
      int totalProducts = 0;
      String originalFilename = '';
      String importId = '';
      String sourceLabel = 'Excel Upload';

      final localMeta = await _db.select(_db.inventoryMetas).getSingleOrNull();

      if (!skipCheck) {
        final res = await _api.get(ApiEndpoints.inventoryVersion);
        final data = res['data'] as Map<String, dynamic>?;
        if (data == null) return false;

        serverVersion = data['version'] as String? ?? 'v0';
        totalProducts = int.tryParse((data['total_products'] ?? 0).toString()) ?? 0;
        originalFilename = (data['original_filename'] as String? ?? '').trim();
        importId = (data['import_id'] as String? ?? '').trim();
        sourceLabel = (data['source_label'] as String? ?? 'Excel Upload').trim();

        if (!force && localMeta != null && localMeta.currentVersion == serverVersion) {
          return false;
        }
      }

      String url = ApiEndpoints.inventoryDownload;
      if (localMeta != null && !force) {
        url += '?since_date=${Uri.encodeComponent(localMeta.lastUpdated)}';
      }

      onProgress?.call(0.1);
      final downloadRes = await _api.get(url);
      final downloadData = downloadRes['data'] as Map<String, dynamic>?;
      final items = downloadData?['items'] as List<dynamic>?;

      if (items == null) return false;

      if (skipCheck || originalFilename.isEmpty) {
        serverVersion = downloadData?['version'] as String? ?? serverVersion;
        originalFilename = (downloadData?['original_filename'] as String? ?? originalFilename).trim();
        importId = (downloadData?['import_id'] as String? ?? importId).trim();
        sourceLabel = (downloadData?['source_label'] as String? ?? sourceLabel).trim();
        if (totalProducts == 0) totalProducts = items.length;
      }

      // Atomic SQLite transaction: if anything fails inside, prior catalog & filename stay intact
      await _db.transaction(() async {
        if (localMeta == null || force) {
          await _db.delete(_db.inventory).go();
        }

        const chunkSize = 500;
        for (var i = 0; i < items.length; i += chunkSize) {
          final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
          final chunk = items.sublist(i, end);

          await _db.batch((batch) {
            for (final rawItem in chunk) {
              final item = rawItem as Map<String, dynamic>;
              final partNo = (item['part_no'] ?? '').toString().trim().toUpperCase();
              if (partNo.isEmpty) continue;
              batch.insert(
                _db.inventory,
                InventoryCompanion.insert(
                  partNo: partNo,
                  barcode: (item['barcode'] ?? '').toString().trim(),
                  description: Value(item['description']?.toString()),
                  location: normalizeLocation(item['location']),
                  price: Value(double.tryParse(item['price']?.toString() ?? '') ?? 0.0),
                  stock: Value(int.tryParse(item['stock']?.toString() ?? '') ?? 0),
                  version: serverVersion,
                ),
                mode: InsertMode.insertOrReplace,
              );
            }
          });

          if (items.isNotEmpty) {
            onProgress?.call(0.1 + (0.9 * (end / items.length)));
          }
        }

        final actualCount = await _db.inventory.count().getSingle();

        // Update local meta ONLY after all rows verified and inserted
        await _db.delete(_db.inventoryMetas).go();
        await _db.into(_db.inventoryMetas).insert(
              InventoryMetasCompanion.insert(
                currentVersion: serverVersion,
                totalProducts: actualCount > 0 ? actualCount : totalProducts,
                lastUpdated: DateTime.now().toIso8601String(),
                originalFilename: Value(originalFilename),
                importId: Value(importId),
                sourceLabel: Value(sourceLabel),
              ),
            );
      });

      await _db.into(_db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(key: 'last_sync_status', value: 'success'),
          );
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(key: 'last_sync_time', value: DateTime.now().toIso8601String()),
          );
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(key: 'last_sync_error', value: ''),
          );
      return true;
    } catch (e) {
      try {
        await _db.into(_db.appSettings).insertOnConflictUpdate(
              AppSettingsCompanion.insert(key: 'last_sync_status', value: 'failed'),
            );
        await _db.into(_db.appSettings).insertOnConflictUpdate(
              AppSettingsCompanion.insert(key: 'last_sync_error', value: e.toString()),
            );
      } catch (_) {}
      return false;
    }
  }

  /// Admin remote catalog listing & edit helpers
  Future<Map<String, dynamic>> fetchAdminInventory({
    int page = 1,
    int limit = 25,
    String search = '',
    String searchBy = 'all',
  }) async {
    return _api.get(ApiEndpoints.inventory, queryParams: {
      'page': page,
      'limit': limit,
      if (search.isNotEmpty) 'search': search,
      'searchBy': searchBy,
    });
  }

  Future<Map<String, int>> getDatabaseSummary() async {
    final invCount = await _db.inventory.count().getSingle();
    final scanCount = await _db.scanEvents.count().getSingle();
    final pendingScans = await (_db.select(_db.scanEvents)..where((t) => t.isSynced.equals(0))).get();
    final partsMasterCount = await _db.partsMaster.count().getSingle();

    return {
      'inventory': invCount,
      'scan_events': scanCount,
      'pending_scans': pendingScans.length,
      'parts_master': partsMasterCount,
    };
  }

  Future<List<String>> getAllPartNumbers() async {
    final query = _db.selectOnly(_db.inventory)..addColumns([_db.inventory.partNo]);
    final result = await query.map((row) => row.read(_db.inventory.partNo)).get();
    return result.where((e) => e != null).cast<String>().toList();
  }

  Future<Map<String, String>> getAllPartLocations() async {
    final query = _db.selectOnly(_db.inventory)..addColumns([_db.inventory.partNo, _db.inventory.location]);
    final result = await query.map((row) {
      return MapEntry(
        row.read(_db.inventory.partNo) ?? '',
        normalizeLocation(row.read(_db.inventory.location)),
      );
    }).get();

    return Map.fromEntries(result.where((e) => e.key.isNotEmpty));
  }

  Future<List<InventoryData>> searchLocalInventory(String query, {String field = 'all', int limit = 50}) async {
    final clean = query.trim();
    if (clean.isEmpty) return [];
    final like = '%$clean%';

    final stmt = _db.select(_db.inventory)
      ..where((t) {
        switch (field) {
          case 'part_no':
            return t.partNo.like(like);
          case 'barcode':
            return t.barcode.like(like);
          case 'description':
            return t.description.like(like);
          case 'location':
            return t.location.like(like);
          default:
            return t.partNo.like(like) |
                t.barcode.like(like) |
                t.description.like(like) |
                t.location.like(like);
        }
      })
      ..limit(limit);

    return stmt.get();
  }
}

@riverpod
InventoryRepository inventoryRepository(InventoryRepositoryRef ref) {
  return InventoryRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  );
}
