import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

import 'helpers/test_helpers.dart';

PulseConfig _config(
  CapturingTransport transport, {
  BreadcrumbLevel minLogLevel = BreadcrumbLevel.info,
  bool captureDebugPrint = false,
  bool enabled = true,
  PulseSanitizationConfig sanitization = const PulseSanitizationConfig(),
}) =>
    PulseConfig(
      dsn: 'https://k@h.com/p',
      environment: 'test',
      transport: transport,
      enabled: enabled,
      captureFlutterErrors: false,
      captureUnhandledErrors: false,
      captureAppLifecycle: false,
      minLogLevel: minLogLevel,
      captureDebugPrint: captureDebugPrint,
      sanitization: sanitization,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CapturingTransport transport;

  List<BreadcrumbEvent> logs() => transport.captured
      .whereType<BreadcrumbEvent>()
      .where((b) => b.category == 'log')
      .toList(growable: false);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    Pulse.reset();
    transport = CapturingTransport();
  });
  tearDown(Pulse.reset);

  group('Pulse.log', () {
    test('records a log breadcrumb with level and logger name', () async {
      await Pulse.initialize(_config(transport));

      Pulse.log(() => 'Loaded 3 items',
          name: 'cart', level: BreadcrumbLevel.warning);
      await settle();

      final log = logs().single;
      expect(log.message, 'Loaded 3 items');
      expect(log.level, BreadcrumbLevel.warning);
      expect(log.data, {'logger': 'cart'});
    });

    test('has no data when no name or error is given', () async {
      await Pulse.initialize(_config(transport));
      Pulse.log(() => 'plain');
      await settle();
      expect(logs().single.data, isNull);
    });

    test('does not evaluate the message below minLogLevel', () async {
      await Pulse.initialize(_config(transport));
      var evaluated = false;

      Pulse.log(() {
        evaluated = true;
        return 'noisy';
      }, level: BreadcrumbLevel.debug);
      await settle();

      expect(evaluated, isFalse);
      expect(logs(), isEmpty);
    });

    test('records debug logs when minLogLevel is lowered', () async {
      await Pulse.initialize(
          _config(transport, minLogLevel: BreadcrumbLevel.debug));
      Pulse.log(() => 'detail', level: BreadcrumbLevel.debug);
      await settle();
      expect(logs().single.level, BreadcrumbLevel.debug);
    });

    test('does not evaluate the message before init or when disabled',
        () async {
      var evaluated = false;
      String message() {
        evaluated = true;
        return 'x';
      }

      Pulse.log(message);
      expect(evaluated, isFalse);

      await Pulse.initialize(_config(transport, enabled: false));
      Pulse.log(message);
      expect(evaluated, isFalse);
    });

    test('a throwing message closure is swallowed', () async {
      await Pulse.initialize(_config(transport));
      expect(
        () => Pulse.log(() => throw StateError('bad')),
        returnsNormally,
      );
      await settle();
      expect(logs(), isEmpty);
    });

    test('records error, error type and stack trace', () async {
      await Pulse.initialize(_config(transport));
      final st = StackTrace.current;

      Pulse.log(
        () => 'Payment failed',
        level: BreadcrumbLevel.error,
        error: const FormatException('bad card'),
        stackTrace: st,
      );
      await settle();

      final data = logs().single.data!;
      expect(data['error'], 'FormatException: bad card');
      expect(data['error_type'], 'FormatException');
      expect(data['stack_trace'], isA<String>());
    });

    test('caps long messages', () async {
      await Pulse.initialize(_config(transport));
      Pulse.log(() => 'a' * 1500);
      await settle();

      final message = logs().single.message;
      expect(message, startsWith('a' * 1000));
      expect(message, endsWith('… [500 more chars]'));
    });

    test('messages go through string redaction patterns', () async {
      await Pulse.initialize(_config(
        transport,
        sanitization: PulseSanitizationConfig(
          stringRedactionPatterns: [RegExp(r'Bearer \S+')],
        ),
      ));
      Pulse.log(() => 'calling API with Bearer abc.def');
      await settle();
      expect(logs().single.message, 'calling API with [REDACTED]');
    });

    test('logs are attached to later errors', () async {
      await Pulse.initialize(_config(transport));
      Pulse.log(() => 'before the crash', name: 'checkout');
      Pulse.captureException(Exception('boom'));
      await settle();

      final error = transport.captured.whereType<ExceptionEvent>().single;
      expect(
        error.breadcrumbs.map((b) => b.message),
        contains('before the crash'),
      );
    });
  });

  group('captureDebugPrint', () {
    test('is off by default', () async {
      final original = debugPrint;
      await Pulse.initialize(_config(transport));
      expect(identical(debugPrint, original), isTrue);
    });

    test('records debugPrint lines and still calls the original', () async {
      final printed = <String?>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message);
      addTearDown(() => debugPrint = original);

      await Pulse.initialize(_config(transport, captureDebugPrint: true));
      debugPrint('hello from the app');
      await settle();

      expect(printed, ['hello from the app']);
      final log = logs().single;
      expect(log.message, 'hello from the app');
      expect(log.data, {'logger': 'debugPrint'});
    });

    test('is restored on close and on reset', () async {
      final original = debugPrint;

      await Pulse.initialize(_config(transport, captureDebugPrint: true));
      expect(identical(debugPrint, original), isFalse);
      await Pulse.close();
      expect(identical(debugPrint, original), isTrue);

      await Pulse.initialize(_config(transport, captureDebugPrint: true));
      Pulse.reset();
      expect(identical(debugPrint, original), isTrue);
    });

    test('keeps a later wrapper working after close', () async {
      final original = debugPrint;
      addTearDown(() => debugPrint = original);
      await Pulse.initialize(_config(transport, captureDebugPrint: true));

      final seen = <String?>[];
      final pulseWrapper = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        seen.add(message);
        pulseWrapper(message, wrapWidth: wrapWidth);
      };
      await Pulse.close();

      expect(() => debugPrint('after close'), returnsNormally);
      expect(seen, ['after close']);
      expect(logs(), isEmpty, reason: 'nothing is recorded after close');
    });

    test('ignores empty lines and respects minLogLevel', () async {
      await Pulse.initialize(_config(
        transport,
        captureDebugPrint: true,
        minLogLevel: BreadcrumbLevel.warning,
      ));
      debugPrint('');
      debugPrint('info-level line');
      await settle();
      expect(logs(), isEmpty);
    });
  });
}
