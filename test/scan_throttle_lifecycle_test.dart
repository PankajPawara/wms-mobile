import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/network/api_client.dart';
import 'package:wms_mobile/core/services/scan_throttle_service.dart';

void main() {
  group('ScanThrottleController', () {
    test('suppresses rapid duplicate barcode detections within debounce window', () {
      final ctrl = ScanThrottleController(frameDebounce: const Duration(milliseconds: 1200));
      final t0 = DateTime(2026, 11, 28, 10, 0, 0);

      expect(ctrl.shouldDebounce('06439-MAK-003', now: t0), isFalse);
      expect(
        ctrl.shouldDebounce(' 06439-mak-003 ', now: t0.add(const Duration(milliseconds: 300))),
        isTrue,
      );
      expect(
        ctrl.shouldDebounce('06439-MAK-003', now: t0.add(const Duration(milliseconds: 1250))),
        isFalse,
      );
      expect(ctrl.suppressedDuplicates, 1);
      ctrl.dispose();
    });

    test('coalesces identical in-flight requests to single backend call', () async {
      final ctrl = ScanThrottleController();
      int networkCalls = 0;
      final blocker = Completer<String>();

      final f1 = ctrl.enqueueLookup<String>('BAR123', () {
        networkCalls++;
        return blocker.future;
      });
      await Future.delayed(const Duration(milliseconds: 10));
      final f2 = ctrl.enqueueLookup<String>('bar123', () async {
        networkCalls++;
        return 'SECOND';
      });

      blocker.complete('PART_FOUND');
      expect(await f1, 'PART_FOUND');
      expect(await f2, 'PART_FOUND');
      expect(networkCalls, 1);
      ctrl.dispose();
    });

    test('enforces bounded queue maxQueueSize = 5 by dropping oldest overflow item', () async {
      final ctrl = ScanThrottleController(maxQueueSize: 5);
      final firstBlocker = Completer<String>();
      final results = <Future<String?>>[];

      results.add(ctrl.enqueueLookup<String>('B0', () => firstBlocker.future));
      await Future.delayed(const Duration(milliseconds: 5));

      for (int i = 1; i <= 6; i++) {
        results.add(ctrl.enqueueLookup<String>('B$i', () async => 'OK_$i'));
      }

      // B1 was pushed into queue first, then evicted when B6 exceeded maxQueueSize=5
      expect(await results[1], isNull);

      firstBlocker.complete('OK_0');
      expect(await results[0], 'OK_0');
      expect(await results[6], 'OK_6');
      ctrl.dispose();
    });

    test('pauses lookups when backend returns HTTP 429 Retry-After', () async {
      final ctrl = ScanThrottleController();

      final res429 = await ctrl.enqueueLookup<String>('RATE_TEST', () async {
        throw ApiException(
          message: 'Too many requests',
          errorCode: 'RATE_LIMITED',
          statusCode: 429,
          retryAfterSeconds: 20,
        );
      });

      expect(res429, isNull);
      expect(ctrl.isCooldownActive('ANY_BARCODE'), isTrue);

      final suppressed = await ctrl.enqueueLookup<String>('ANOTHER_BARCODE', () async => 'SHOULD_NOT_RUN');
      expect(suppressed, isNull);
      expect(ctrl.totalRequestsIssued, 1);
      ctrl.dispose();
    });

    test('disposal cancels queued lookups safely without throwing', () async {
      final ctrl = ScanThrottleController();
      final blocker = Completer<String>();

      final f1 = ctrl.enqueueLookup<String>('INFLIGHT', () => blocker.future);
      await Future.delayed(const Duration(milliseconds: 5));
      final f2 = ctrl.enqueueLookup<String>('QUEUED', () async => 'NEVER');

      ctrl.dispose();
      blocker.complete('DONE_LATE');

      expect(await f2, isNull);
      expect(await f1, isNull);
    });
  });

  testWidgets('navigator pop during in-flight scan lookup causes zero _dependents assertions', (tester) async {
    final ctrl = ScanThrottleController();
    final completer = Completer<String>();

    await tester.pumpWidget(
      MaterialApp(
        home: _TestScannerHost(ctrl: ctrl, pendingCompleter: completer),
      ),
    );

    await tester.tap(find.text('Open Scanner'));
    await tester.pumpAndSettle();

    // Pop route while async scan request is still pending
    await tester.tap(find.text('Exit'));
    await tester.pumpAndSettle();

    // Complete after teardown — should never call setState on disposed element
    completer.complete('LATE_RESULT');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(ctrl.isDisposed, isTrue);
  });
}

class _TestScannerHost extends StatelessWidget {
  final ScanThrottleController ctrl;
  final Completer<String> pendingCompleter;

  const _TestScannerHost({required this.ctrl, required this.pendingCompleter});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => _DummyScannerRoute(ctrl: ctrl, pendingCompleter: pendingCompleter),
              ),
            );
          },
          child: const Text('Open Scanner'),
        ),
      ),
    );
  }
}

class _DummyScannerRoute extends StatefulWidget {
  final ScanThrottleController ctrl;
  final Completer<String> pendingCompleter;

  const _DummyScannerRoute({required this.ctrl, required this.pendingCompleter});

  @override
  State<_DummyScannerRoute> createState() => _DummyScannerRouteState();
}

class _DummyScannerRouteState extends State<_DummyScannerRoute> {
  String _status = 'idle';

  @override
  void initState() {
    super.initState();
    widget.ctrl.enqueueLookup<String>('SCAN_X', () => widget.pendingCompleter.future).then((val) {
      if (!mounted || val == null) return;
      setState(() => _status = val);
    });
  }

  @override
  void dispose() {
    widget.ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text(_status),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Exit'),
          ),
        ],
      ),
    );
  }
}
