import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev/pulse_dev.dart' show PulseEventObserver;
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

import 'helpers/test_helpers.dart';

final class _Recorder implements PulseEventObserver {
  final List<PulseEvent> events = [];
  @override
  void onEvent(PulseEvent event) => events.add(event);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CapturingTransport transport;

  setUp(() async {
    Pulse.reset();
    transport = CapturingTransport();
    await Pulse.initialize(testConfig(transport: transport));
  });
  tearDown(Pulse.reset);

  group('tags and user', () {
    test('are attached to subsequent events and sanitized', () async {
      Pulse.setTag('flavor', 'staging');
      Pulse.setTag('session_token', 'abc');
      Pulse.setUser(const PulseUser(id: 'u1', data: {'password': 'x'}));
      Pulse.track('opened');
      await Future<void>.delayed(Duration.zero);

      final ctx = transport.captured.single.context;
      expect(ctx.tags, {'flavor': 'staging', 'session_token': '[REDACTED]'});
      expect(ctx.user!.id, 'u1');
      expect(ctx.user!.data['password'], '[REDACTED]');
    });

    test('removeTag and setUser(null) clear scope', () async {
      Pulse.setTag('a', '1');
      Pulse.setUser(const PulseUser(id: 'u1'));
      Pulse.removeTag('a');
      Pulse.setUser(null);
      Pulse.track('x');
      await Future<void>.delayed(Duration.zero);

      final ctx = transport.captured.single.context;
      expect(ctx.tags, isEmpty);
      expect(ctx.user, isNull);
    });

    test('earlier events keep the scope they were captured with', () async {
      Pulse.setTag('step', '1');
      Pulse.track('a');
      Pulse.setTag('step', '2');
      Pulse.track('b');
      await Future<void>.delayed(Duration.zero);

      expect(transport.captured.map((e) => e.context.tags['step']), ['1', '2']);
    });

    test('are safe no-ops before initialize', () {
      Pulse.reset();
      expect(() => Pulse.setTag('a', 'b'), returnsNormally);
      expect(() => Pulse.removeTag('a'), returnsNormally);
      expect(() => Pulse.setUser(null), returnsNormally);
      expect(() => Pulse.setCurrentRoute('/x'), returnsNormally);
      expect(Pulse.currentRoute, isNull);
    });
  });

  group('shared pipeline', () {
    test('network events reach event observers and carry scope', () async {
      final recorder = _Recorder();
      Pulse.addEventObserver(recorder);
      Pulse.setCurrentRoute('/feed');

      Pulse.network!.capture(
        method: 'GET',
        url: 'https://api.example.com/feed',
        duration: const Duration(milliseconds: 10),
        success: true,
        statusCode: 200,
      );
      await Future<void>.delayed(Duration.zero);

      final net = recorder.events.whereType<NetworkEvent>().single;
      expect(net.context.route, '/feed');
      expect(transport.captured.whereType<NetworkEvent>(), hasLength(1));
    });

    test('Flutter errors go through the facade client with breadcrumbs',
        () async {
      Pulse.reset();
      final previous = FlutterError.onError;
      FlutterError.onError = (_) {};
      transport = CapturingTransport();
      await Pulse.initialize(
        testConfig(transport: transport, captureFlutterErrors: true),
      );
      final recorder = _Recorder();
      Pulse.addEventObserver(recorder);

      Pulse.addBreadcrumb('tapped buy');
      FlutterError.onError!(
        FlutterErrorDetails(exception: Exception('render failed')),
      );
      await Future<void>.delayed(Duration.zero);

      final error = recorder.events.whereType<ExceptionEvent>().single;
      expect(error.handled, isFalse);
      expect(error.breadcrumbs.map((b) => b.message), contains('tapped buy'));

      Pulse.reset();
      FlutterError.onError = previous;
    });
  });
}
