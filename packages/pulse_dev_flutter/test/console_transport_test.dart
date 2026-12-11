import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
// Only pulse_dev_flutter: ConsoleTransport must be re-exported.
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(Pulse.reset);
  tearDown(Pulse.reset);

  test('accepts debugPrint as its output, as the README shows', () {
    expect(ConsoleTransport(output: debugPrint), isA<PulseTransport>());
  });

  test('prints captured events through Pulse', () async {
    final lines = <String>[];
    await Pulse.initialize(
      PulseConfig(
        dsn: 'https://test-key@test.host.com/test-project',
        environment: 'test',
        transport: ConsoleTransport(output: lines.add),
        captureFlutterErrors: false,
        captureUnhandledErrors: false,
        captureAppLifecycle: false,
      ),
    );
    Pulse.track('checkout');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lines, contains('[Pulse] custom checkout'));
  });
}
