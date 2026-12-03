import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';
import 'package:pulse_dev_flutter/src/performance/flutter_performance_integration.dart';
import 'package:pulse_dev_flutter/src/pulse_client.dart';

import '../helpers/test_helpers.dart';

/// Builds a [FrameTiming] with the given build/raster work and an extra
/// [vsyncWaitMs] before the build starts (counted in totalSpan only).
FrameTiming frame({
  required int buildMs,
  required int rasterMs,
  int vsyncWaitMs = 0,
}) {
  const ms = 1000; // microseconds
  const vsyncStart = 0;
  final buildStart = vsyncWaitMs * ms;
  final buildFinish = buildStart + buildMs * ms;
  final rasterStart = buildFinish;
  final rasterFinish = rasterStart + rasterMs * ms;
  return FrameTiming(
    vsyncStart: vsyncStart,
    buildStart: buildStart,
    buildFinish: buildFinish,
    rasterStart: rasterStart,
    rasterFinish: rasterFinish,
    rasterFinishWallTime: rasterFinish,
  );
}

void main() {
  late CapturingTransport transport;
  late PulseClient client;
  late FlutterPerformanceIntegration integration;

  List<BreadcrumbEvent> sent() =>
      transport.captured.whereType<BreadcrumbEvent>().toList(growable: false);

  List<BreadcrumbEvent> slowFrameCrumbs() => sent()
      .where((b) => b.category == 'ui.performance')
      .toList(growable: false);

  setUp(() {
    transport = CapturingTransport();
    final config = testConfig(transport: transport);
    client = PulseClient(config: config, context: const PulseContext());
    integration = FlutterPerformanceIntegration(config, client);
  });

  tearDown(() => integration.uninstall());

  group('isSlowFrame', () {
    const budget = Duration(milliseconds: 16);

    test('frames within budget are not slow', () {
      expect(
        FlutterPerformanceIntegration.isSlowFrame(
          build: const Duration(milliseconds: 5),
          raster: const Duration(milliseconds: 10),
          budget: budget,
        ),
        isFalse,
      );
    });

    test('slow build or slow raster is slow', () {
      expect(
        FlutterPerformanceIntegration.isSlowFrame(
          build: const Duration(milliseconds: 17),
          raster: Duration.zero,
          budget: budget,
        ),
        isTrue,
      );
      expect(
        FlutterPerformanceIntegration.isSlowFrame(
          build: Duration.zero,
          raster: const Duration(milliseconds: 30),
          budget: budget,
        ),
        isTrue,
      );
    });

    test('compares at sub-millisecond precision', () {
      expect(
        FlutterPerformanceIntegration.isSlowFrame(
          build: const Duration(microseconds: 16001),
          raster: Duration.zero,
          budget: budget,
        ),
        isTrue,
      );
    });
  });

  group('handleFrameTimings', () {
    testWidgets('ignores vsync wait: 18 ms frames with little work are fine',
        (tester) async {
      // Regression: on the iOS simulator every frame spans ~18 ms because of
      // vsync, which used to report every frame as slow.
      integration.handleFrameTimings([
        for (var i = 0; i < 50; i++)
          frame(buildMs: 1, rasterMs: 2, vsyncWaitMs: 15),
      ]);
      await tester.pump(const Duration(seconds: 2));
      expect(slowFrameCrumbs(), isEmpty);
    });

    testWidgets('reports the first slow frame immediately', (tester) async {
      integration.handleFrameTimings([frame(buildMs: 40, rasterMs: 5)]);
      await tester.pump();
      final crumbs = slowFrameCrumbs();
      expect(crumbs, hasLength(1));
      expect(crumbs.single.message, 'Slow frame detected');
      expect(crumbs.single.level, BreadcrumbLevel.warning);
      expect(crumbs.single.data, {
        'frames': 1,
        'duration_ms': 45,
        'build_ms': 40,
        'raster_ms': 5,
        'budget_ms': 16,
      });
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('continuous jank yields at most one breadcrumb per interval',
        (tester) async {
      // 3 seconds of jank, delivered in 100 ms batches of 6 slow frames.
      for (var i = 0; i < 30; i++) {
        integration.handleFrameTimings([
          for (var f = 0; f < 6; f++) frame(buildMs: 20, rasterMs: 4),
        ]);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(seconds: 2));

      final crumbs = slowFrameCrumbs();
      // Leading report + one per elapsed interval, instead of 180.
      expect(crumbs.length, inInclusiveRange(3, 4));
      final total =
          crumbs.fold<int>(0, (sum, b) => sum + (b.data!['frames'] as int));
      expect(total, 180, reason: 'no slow frame is lost, only aggregated');
      expect(crumbs.last.message, startsWith('Slow frames detected ('));
    });

    testWidgets('aggregate keeps the worst build and raster times',
        (tester) async {
      integration.handleFrameTimings([frame(buildMs: 20, rasterMs: 1)]);
      integration.handleFrameTimings([
        frame(buildMs: 25, rasterMs: 3),
        frame(buildMs: 2, rasterMs: 50),
      ]);
      await tester.pump(const Duration(seconds: 1));

      final aggregate = slowFrameCrumbs().last;
      expect(aggregate.message, 'Slow frames detected (2)');
      expect(aggregate.data!['frames'], 2);
      expect(aggregate.data!['build_ms'], 25);
      expect(aggregate.data!['raster_ms'], 50);
      expect(aggregate.data!['duration_ms'], 52);
      // A report re-arms the interval timer; stop it before the test ends.
      integration.uninstall();
    });

    testWidgets('a new burst after a quiet interval reports immediately',
        (tester) async {
      integration.handleFrameTimings([frame(buildMs: 30, rasterMs: 1)]);
      await tester.pump(const Duration(seconds: 3));
      integration.handleFrameTimings([frame(buildMs: 30, rasterMs: 1)]);
      await tester.pump();
      expect(slowFrameCrumbs(), hasLength(2));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('slow frames no longer evict other breadcrumbs',
        (tester) async {
      client.addBreadcrumb('push /checkout', category: 'navigation');
      for (var i = 0; i < 80; i++) {
        client.addBreadcrumb('tap $i', category: 'ui.action');
      }
      for (var i = 0; i < 20; i++) {
        integration.handleFrameTimings([
          for (var f = 0; f < 10; f++) frame(buildMs: 20, rasterMs: 1),
        ]);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(seconds: 2));
      // The default buffer holds 100; 81 + a handful of throttled reports
      // still fit, where 200 per-frame reports used to push them out.
      client.captureException(Exception('boom'));
      await tester.pump();
      final error = transport.captured.whereType<ExceptionEvent>().single;
      expect(
        error.breadcrumbs.map((b) => b.message),
        contains('push /checkout'),
      );
    });

    testWidgets('respects a custom threshold', (tester) async {
      final relaxedTransport = CapturingTransport();
      final config = PulseConfig(
        dsn: 'https://k@h.com/p',
        transport: relaxedTransport,
        captureFlutterErrors: false,
        captureUnhandledErrors: false,
        performance: const PulsePerformanceConfig(
          slowOperationThreshold: Duration(milliseconds: 50),
        ),
      );
      final relaxed =
          PulseClient(config: config, context: const PulseContext());
      final relaxedIntegration = FlutterPerformanceIntegration(config, relaxed);
      relaxedIntegration.handleFrameTimings([frame(buildMs: 40, rasterMs: 1)]);
      await tester.pump();
      expect(relaxedTransport.captured, isEmpty);
      relaxedIntegration.uninstall();
    });
  });

  group('install / uninstall', () {
    testWidgets('uninstall cancels a pending report and is idempotent',
        (tester) async {
      integration.handleFrameTimings([frame(buildMs: 30, rasterMs: 1)]);
      integration.handleFrameTimings([frame(buildMs: 30, rasterMs: 1)]);
      integration.uninstall();
      integration.uninstall();
      await tester.pump(const Duration(seconds: 2));
      // Only the leading report; the pending aggregate was dropped.
      expect(slowFrameCrumbs(), hasLength(1));
    });

    testWidgets('install is idempotent and uninstall removes the hook',
        (tester) async {
      integration
        ..install()
        ..install()
        ..uninstall();
      // Nothing to assert on the binding directly; this must not throw and
      // must leave no timers pending (checked by the test framework).
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
