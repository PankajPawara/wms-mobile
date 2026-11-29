import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/secure_storage.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/notification_model.dart';

part 'notification_provider.g.dart';

@Riverpod(keepAlive: true)
class NotificationNotifier extends _$NotificationNotifier {
  Timer? _pollingTimer;

  @override
  Future<List<NotificationModel>> build() async {
    _startPolling();
    ref.onDispose(() {
      _pollingTimer?.cancel();
    });
    return _fetchNotifications();
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      try {
        final items = await _fetchNotifications();
        state = AsyncValue.data(items);
      } catch (_) {}
    });
  }

  NotificationModel _mapUnifiedItem(Map<String, dynamic> e) {
    final source = e['source']?.toString() ?? 'notification';
    final rawCat = e['raw_category']?.toString() ?? '';
    final type = rawCat.isNotEmpty
        ? rawCat
        : (e['type']?.toString() ??
            switch (e['category']?.toString()) {
              'announcement' => 'ANNOUNCEMENT',
              'update' => 'INVENTORY_UPDATE',
              'request' => 'REQUEST',
              _ => 'GENERAL',
            });
    final existingMeta = (e['metadata'] is Map)
        ? Map<String, dynamic>.from(e['metadata'] as Map)
        : <String, dynamic>{};
    existingMeta['source'] = source;
    existingMeta['category'] = e['category'] ?? 'announcement';
    existingMeta['priority'] = e['priority'] ?? 'normal';
    if (e['request_code'] != null) existingMeta['request_code'] = e['request_code'];
    if (e['request_status'] != null) existingMeta['request_status'] = e['request_status'];

    return NotificationModel(
      id: (e['id'] ?? e['_id'] ?? '').toString(),
      userId: e['recipient_id']?.toString(),
      title: (e['title'] ?? '').toString(),
      message: (e['body'] ?? e['message'] ?? '').toString(),
      type: type,
      metadata: existingMeta,
      isRead: e['is_read'] == true,
      isActioned: e['is_actioned'] == true,
      createdAt: DateTime.tryParse((e['published_at'] ?? e['createdAt'] ?? '').toString()) ?? DateTime.now(),
    );
  }

  Future<List<NotificationModel>> _fetchNotifications() async {
    if (ref.read(authNotifierProvider).status != AuthStatus.authenticated) {
      return const [];
    }
    final client = ref.read(apiClientProvider);
    try {
      final res = await client.get(ApiEndpoints.communications, queryParams: {'limit': 40});
      final items = (res['data']?['items'] as List<dynamic>?) ?? const [];
      return items.whereType<Map>().map((e) => _mapUnifiedItem(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return state.valueOrNull ?? const [];
    }
  }

  Future<void> refresh() async {
    if (!state.hasValue) {
      state = const AsyncValue.loading();
    }
    state = await AsyncValue.guard(() => _fetchNotifications());
  }

  String _extractErrorMessage(Object e, String fallback) {
    if (e is ApiException) return e.message;
    if (e is DioException) {
      if (e.error is ApiException) return (e.error as ApiException).message;
      final data = e.response?.data;
      if (data is Map && data['message'] != null) return data['message'].toString();
    }
    return fallback;
  }

  Future<({bool success, String message, String? requestId, String? requestSecret, String? employeeId})>
      requestPasswordResetDetailed(String employeeId, {String? fcmToken}) async {
    final client = ref.read(apiClientProvider);
    final storage = ref.read(secureStorageProvider);
    try {
      String? token = fcmToken;
      if ((token == null || token.isEmpty) && Firebase.apps.isNotEmpty) {
        try {
          token = await FirebaseMessaging.instance.getToken();
        } catch (_) {}
      }

      final res = await client.post(
        ApiEndpoints.resetRequest,
        data: {
          'employee_id': employeeId,
          if (token != null && token.isNotEmpty) 'fcm_token': token,
        },
      );

      final data = res['data'] as Map<String, dynamic>? ?? const {};
      final req = data['request'] as Map<String, dynamic>? ?? const {};
      final reqId = req['_id']?.toString();
      final reqSecret = req['request_secret']?.toString();
      final resolvedEmpId = (req['employee_id']?.toString() ?? employeeId).toUpperCase();

      if (reqId != null && reqId.isNotEmpty && reqSecret != null && reqSecret.isNotEmpty) {
        await storage.savePendingResetRequest(
          requestId: reqId,
          requestSecret: reqSecret,
          employeeId: resolvedEmpId,
          notifiedStatus: 'PENDING',
        );
      }

      return (
        success: true,
        message: res['message']?.toString() ?? 'Password reset request submitted to administrator.',
        requestId: reqId,
        requestSecret: reqSecret,
        employeeId: resolvedEmpId,
      );
    } catch (e) {
      return (
        success: false,
        message: _extractErrorMessage(e, 'Unable to submit reset request. Verify Employee ID or try again.'),
        requestId: null,
        requestSecret: null,
        employeeId: null,
      );
    }
  }

  Future<bool> requestPasswordReset(String employeeId) async {
    final result = await requestPasswordResetDetailed(employeeId);
    return result.success;
  }

  Future<Map<String, dynamic>?> checkPendingResetStatus() async {
    final storage = ref.read(secureStorageProvider);
    final saved = await storage.getPendingResetRequest();
    if (saved == null) return null;

    final client = ref.read(apiClientProvider);
    try {
      final res = await client.get(
        ApiEndpoints.resetRequestStatus(saved['requestId']!),
        queryParams: {'secret': saved['requestSecret']},
      );
      final data = res['data'] as Map<String, dynamic>?;
      return data;
    } catch (e) {
      if (e is DioException && (e.response?.statusCode == 403 || e.response?.statusCode == 404)) {
        await storage.clearPendingResetRequest();
      }
      return null;
    }
  }

  Future<bool> actionResetRequest(String id, String action) async {
    final client = ref.read(apiClientProvider);
    try {
      await client.patch('/notifications/$id/action', data: {
        'action': action,
      });
      await refresh();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> markAllAsRead() async {
    if (state.hasValue && state.value != null) {
      final updated = state.value!.map((e) => e.copyWith(isRead: true)).toList();
      state = AsyncValue.data(updated);
    }

    final client = ref.read(apiClientProvider);
    try {
      await client.post(ApiEndpoints.communicationsReadAll);
      final fresh = await _fetchNotifications();
      state = AsyncValue.data(fresh);
    } catch (_) {}
  }

  Future<void> markAsRead(String id) async {
    String source = 'notification';
    if (state.hasValue && state.value != null) {
      final updated = state.value!.map((e) {
        if (e.id == id) {
          source = e.metadata['source']?.toString() ?? 'notification';
          return e.copyWith(isRead: true);
        }
        return e;
      }).toList();
      state = AsyncValue.data(updated);
    }

    final client = ref.read(apiClientProvider);
    try {
      await client.post(ApiEndpoints.communicationRead(source, id));
    } catch (_) {}
  }

  Future<bool> deleteNotification(String id, {String? source}) async {
    final previous = state.valueOrNull;
    String resolvedSource = (source != null && source.isNotEmpty) ? source : 'notification';
    if (previous != null) {
      for (final item in previous) {
        if (item.id == id) {
          resolvedSource = item.metadata['source']?.toString() ?? resolvedSource;
          break;
        }
      }
      state = AsyncValue.data(previous.where((e) => e.id != id).toList());
    }

    final client = ref.read(apiClientProvider);
    try {
      await client.delete(ApiEndpoints.communicationDelete(resolvedSource, id));
      return true;
    } catch (_) {
      if (previous != null) {
        state = AsyncValue.data(previous);
      }
      return false;
    }
  }
}