// Regression tests for the 0.3.0 robustness fixes (docs/1.0-readiness.md,
// section A). This file deliberately does not initialize the Flutter
// binding first, like an app that calls Pulse.initialize too early.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

import 'helpers/test_helpers.dart';

void main() {
  tearDown(Pulse.reset);

  test('initialize before the binding exists does not throw (A1)', () async {
    // Performance and app lifecycle integrations need the binding; they are
    // skipped instead of failing initialize.
    final config = PulseConfig(
      dsn: 'unused',
      transport: CapturingTransport(),
      captureAppLifecycle: true,
    );

    await expectLater(Pulse.initialize(config), completes);
    expect(Pulse.isInitialized, isTrue);
    // The integration that needs the binding was skipped, not half-installed.
    expect(Pulse.testClient!.flutterPerformanceIntegration, isNull);
  });

  test('close() completes and resets even if the transport throws (A11)',
      () async {
    await Pulse.initialize(testConfig(transport: _ThrowOnClose()));

    await expectLater(Pulse.close(), completes);
    expect(Pulse.isInitialized, isFalse);
  });

  test('startTransaction never throws (A11)', () async {
    await Pulse.initialize(testConfig());
    expect(() => Pulse.startTransaction('load').finish(), returnsNormally);
  });
}

final class _ThrowOnClose implements PulseTransport {
  @override
  Future<PulseTransportResult> send(PulseEvent event) async =>
      PulseTransportResult.success;

  @override
  Future<void> close() => throw StateError('close failed');
}
