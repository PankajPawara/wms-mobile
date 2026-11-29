import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import '../network/api_client.dart';

/// Bounded, deduplicated, single-flight scanner request controller with
/// HTTP 429 Retry-After backoff, frame debounce, and safe disposal.
class ScanThrottleController {
  final Duration frameDebounce;
  final Duration sameBarcodeCooldown;
  final int maxQueueSize;
  final int maxRetries;

  final Map<String, DateTime> _lastSeenAt = {};
  final Map<String, Future<dynamic>> _inFlight = {};
  final Queue<_QueuedTask<dynamic>> _queue = Queue<_QueuedTask<dynamic>>();
  final Set<String> _queuedKeys = {};

  DateTime? _rateLimitBlockedUntil;
  bool _processingQueue = false;
  bool _disposed = false;
  int _totalRequestsIssued = 0;
  int _suppressedDuplicates = 0;

  ScanThrottleController({
    this.frameDebounce = const Duration(milliseconds: 1200),
    this.sameBarcodeCooldown = const Duration(milliseconds: 2500),
    this.maxQueueSize = 5,
    this.maxRetries = 2,
  });

  int get totalRequestsIssued => _totalRequestsIssued;
  int get suppressedDuplicates => _suppressedDuplicates;
  int get pendingQueueLength => _queue.length;
  bool get isDisposed => _disposed;

  /// Normalizes barcode strings cleanly.
  static String normalizeBarcode(String raw) => raw.trim().toUpperCase();

  /// Returns true if this camera frame detection should be ignored because it
  /// repeats the same barcode within [frameDebounce] or [sameBarcodeCooldown].
  bool shouldDebounce(String rawBarcode, {DateTime? now}) {
    if (_disposed) return true;
    final key = normalizeBarcode(rawBarcode);
    if (key.isEmpty) return true;

    final ts = now ?? DateTime.now();
    final last = _lastSeenAt[key];
    if (last != null && ts.difference(last) < frameDebounce) {
      _suppressedDuplicates++;
      return true;
    }
    _lastSeenAt[key] = ts;
    return false;
  }

  /// Cooldown check specifically before calling remote backend fallback.
  bool isCooldownActive(String rawBarcode, {DateTime? now}) {
    final ts = now ?? DateTime.now();
    if (_rateLimitBlockedUntil != null && ts.isBefore(_rateLimitBlockedUntil!)) {
      return true;
    }
    return false;
  }

  /// Executes [task] with single-flight deduplication and bounded queueing.
  /// Returns null if disposed, duplicate already queued, or rate-limited.
  Future<T?> enqueueLookup<T>(
    String rawBarcode,
    Future<T> Function() task,
  ) {
    if (_disposed) return Future.value(null);
    final key = normalizeBarcode(rawBarcode);
    if (key.isEmpty) return Future.value(null);

    if (isCooldownActive(key)) {
      _suppressedDuplicates++;
      return Future.value(null);
    }

    // Coalesce identical in-flight request
    if (_inFlight.containsKey(key)) {
      _suppressedDuplicates++;
      return _inFlight[key]!.then((v) => v as T?);
    }

    // Coalesce duplicate already waiting in queue
    if (_queuedKeys.contains(key)) {
      _suppressedDuplicates++;
      return Future.value(null);
    }

    // Enforce bounded queue overflow: drop oldest if saturated
    if (_queue.length >= maxQueueSize) {
      final dropped = _queue.removeFirst();
      _queuedKeys.remove(dropped.key);
      if (!dropped.completer.isCompleted) {
        dropped.completer.complete(null);
      }
    }

    final completer = Completer<T?>();
    _queuedKeys.add(key);
    _queue.add(_QueuedTask<T?>(key: key, task: task, completer: completer));
    _drainQueue();
    return completer.future;
  }

  Future<void> _drainQueue() async {
    if (_processingQueue || _disposed) return;
    _processingQueue = true;

    try {
      while (_queue.isNotEmpty && !_disposed) {
        final item = _queue.removeFirst();
        _queuedKeys.remove(item.key);

        if (_disposed) {
          if (!item.completer.isCompleted) item.completer.complete(null);
          continue;
        }

        final future = _executeWithBackoff(item.key, item.task);
        _inFlight[item.key] = future;

        try {
          final result = await future;
          if (!item.completer.isCompleted) {
            item.completer.complete(_disposed ? null : result);
          }
        } catch (e, st) {
          if (!item.completer.isCompleted) {
            item.completer.completeError(e, st);
          }
        } finally {
          _inFlight.remove(item.key);
        }
      }
    } finally {
      _processingQueue = false;
    }
  }

  Future<dynamic> _executeWithBackoff(String key, Future<dynamic> Function() task) async {
    int attempt = 0;
    final rng = Random();

    while (true) {
      if (_disposed) return null;
      _totalRequestsIssued++;
      try {
        return await task();
      } on ApiException catch (e) {
        if (e.statusCode == 429) {
          final waitSec = e.retryAfterSeconds ?? 15;
          _rateLimitBlockedUntil = DateTime.now().add(Duration(seconds: waitSec));
          if (kDebugMode) {
            debugPrint('[ScanThrottle] HTTP 429 for $key — paused for ${waitSec}s');
          }
          return null;
        }
        // Do NOT retry permanent 4xx errors (400, 401, 403, 404, 422)
        if (e.statusCode >= 400 && e.statusCode < 500) {
          rethrow;
        }
        attempt++;
        if (attempt > maxRetries || _disposed) rethrow;
        final jitterMs = rng.nextInt(300);
        final backoffMs = min(4000, (500 * pow(2, attempt - 1)).toInt()) + jitterMs;
        await Future.delayed(Duration(milliseconds: backoffMs));
      } catch (e) {
        attempt++;
        if (attempt > maxRetries || _disposed) rethrow;
        final backoffMs = min(4000, (500 * pow(2, attempt - 1)).toInt());
        await Future.delayed(Duration(milliseconds: backoffMs));
      }
    }
  }

  void clearCooldown(String rawBarcode) {
    _lastSeenAt.remove(normalizeBarcode(rawBarcode));
  }

  void dispose() {
    _disposed = true;
    while (_queue.isNotEmpty) {
      final item = _queue.removeFirst();
      _queuedKeys.remove(item.key);
      if (!item.completer.isCompleted) {
        item.completer.complete(null);
      }
    }
    _inFlight.clear();
  }
}

class _QueuedTask<T> {
  final String key;
  final Future<T> Function() task;
  final Completer<T> completer;

  _QueuedTask({
    required this.key,
    required this.task,
    required this.completer,
  });
}
