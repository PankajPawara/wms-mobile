import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_client.dart';
import '../network/api_endpoints.dart';

/// Work-Hours Render Free-Tier Keep-Alive service.
/// Prevents Render 15-minute idle spin-down during active sessions inside
/// warehouse hours (Mon-Sat, 08:30 AM - 09:30 PM IST).
class KeepAliveService {
  final ApiClient _api;
  Timer? _timer;
  bool _inFlight = false;

  static const Duration pingInterval = Duration(minutes: 10);
  static const Duration idleSkipWindow = Duration(minutes: 8);

  KeepAliveService(this._api);

  /// Evaluates whether [utcNow] falls inside Mon-Sat 08:30 - 21:30 IST (+05:30).
  static bool isWithinWorkHours(DateTime utcNow) {
    final ist = utcNow.toUtc().add(const Duration(hours: 5, minutes: 30));
    if (ist.weekday == DateTime.sunday) return false;
    final mins = ist.hour * 60 + ist.minute;
    return mins >= (8 * 60 + 30) && mins <= (21 * 60 + 30);
  }

  Future<void> preWarm() async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      final conn = await Connectivity().checkConnectivity();
      if (conn.contains(ConnectivityResult.none)) return;
      await _api.get(ApiEndpoints.systemHealth);
    } catch (e) {
      if (kDebugMode) debugPrint('[KeepAlive] silent preWarm error: $e');
    } finally {
      _inFlight = false;
    }
  }

  void startForegroundLoop() {
    _timer?.cancel();
    preWarm();
    _timer = Timer.periodic(pingInterval, (_) async {
      if (!isWithinWorkHours(DateTime.now())) return;
      if (DateTime.now().difference(_api.lastApiActivityAt) < idleSkipWindow) return;
      await preWarm();
    });
  }

  void pause() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    pause();
  }
}

final keepAliveServiceProvider = Provider<KeepAliveService>((ref) {
  final service = KeepAliveService(ref.watch(apiClientProvider));
  ref.onDispose(service.dispose);
  return service;
});
