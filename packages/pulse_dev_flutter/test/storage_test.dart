import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// Only pulse_dev_flutter: FilePulseStorage must be re-exported so apps don't
// need a direct pulse_dev import.
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

import 'helpers/test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    Pulse.reset();
    dir = await Directory.systemTemp.createTemp('pulse_flutter_storage_');
  });

  tearDown(() async {
    Pulse.reset();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  PulseConfig config(PulseTransport transport) => PulseConfig(
        dsn: 'https://test-key@test.host.com/test-project',
        environment: 'test',
        transport: transport,
        captureFlutterErrors: false,
        captureUnhandledErrors: false,
        captureAppLifecycle: false,
        storage: FilePulseStorage(directory: dir.path),
      );

  test('events left from a previous run are sent when Pulse starts', () async {
    // A previous run stored an event but never managed to send it.
    final event = CustomEvent(
      id: 'left-over-1',
      timestamp: DateTime.utc(2024),
      sdkVersion: kPulseSdkVersion,
      appVersion: null,
      environment: 'test',
      platform: PulsePlatform.dart,
      context: PulseContext.empty,
      name: 'left_over',
    );
    await FilePulseStorage(directory: dir.path).store(event);

    // Next launch: nothing new is captured.
    final transport = CapturingTransport();
    await Pulse.initialize(config(transport));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(transport.captured.map((e) => e.id), ['left-over-1']);
    expect(
      await FilePulseStorage(directory: dir.path).retrieveAll(),
      isEmpty,
    );
  });

  test('new events reach the transport through file storage', () async {
    final transport = CapturingTransport();
    await Pulse.initialize(config(transport));
    Pulse.track('checkout');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(
      transport.captured.whereType<CustomEvent>().map((e) => e.name),
      ['checkout'],
    );
  });
}
