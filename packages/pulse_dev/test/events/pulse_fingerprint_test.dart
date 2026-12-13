import 'dart:convert';

import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

const _appStack = '''
#0      StatelessElement.build (package:flutter/src/widgets/framework.dart:5799:49)
#1      CartPage.build (package:shop/cart_page.dart:42:7)
#2      main (file:///Users/jo/shop/lib/main.dart:10:3)
''';

EventPipeline _pipeline(
  CapturingTransport transport, {
  List<EventProcessor> processors = const [],
  PulseSanitizer sanitizer = const DefaultSanitizer(),
}) =>
    EventPipeline(
      processors: processors,
      sanitizer: sanitizer,
      queue: EventQueue(
        storage: InMemoryPulseStorage(),
        transport: transport,
        logger: const NoOpLogger(),
        clock: const SystemClock(),
      ),
      logger: const NoOpLogger(),
    );

void main() {
  group('PulseFingerprint.topAppFrame', () {
    test('skips Flutter and Dart frames', () {
      expect(
        PulseFingerprint.topAppFrame(_appStack),
        'CartPage.build (package:shop/cart_page.dart:42)',
      );
    });

    test('skips Pulse integration packages', () {
      expect(
        PulseFingerprint.topAppFrame(
          '#0      PulseHttpClient.send (package:pulse_http/pulse_http.dart:1:1)\n'
          '#1      Api.load (package:shop/api.dart:7:3)',
        ),
        'Api.load (package:shop/api.dart:7)',
      );
    });

    test('shortens file URIs to the project path', () {
      expect(
        PulseFingerprint.topAppFrame(
          '#0      main (file:///Users/jo/shop/lib/main.dart:10:3)',
        ),
        'main (lib/main.dart:10)',
      );
    });

    test('reads package:stack_trace / web style frames', () {
      expect(
        PulseFingerprint.topAppFrame(
          'dart:async  zone.dart 12:3  _rootRun\n'
          'package:shop/cart_page.dart 42:7  CartPage.build',
        ),
        'CartPage.build (package:shop/cart_page.dart:42)',
      );
    });

    test('returns null when there is no app frame', () {
      expect(
        PulseFingerprint.topAppFrame('#0      foo (dart:async/zone.dart:1:1)'),
        isNull,
      );
      expect(PulseFingerprint.topAppFrame(null), isNull);
    });
  });

  group('PulseFingerprint.compute', () {
    test('uses the type and the first app frame', () {
      final event = EventFactory.exceptionEvent(
        exceptionType: 'StateError',
        stackTrace: StackTrace.fromString(_appStack),
      );
      expect(
        PulseFingerprint.compute(event),
        'StateError|CartPage.build (package:shop/cart_page.dart:42)',
      );
    });

    test('ignores the column, so the same line groups together', () {
      final a = EventFactory.errorEvent(
        stackTrace: StackTrace.fromString('#0  f (package:a/a.dart:3:1)'),
      );
      final b = EventFactory.errorEvent(
        stackTrace: StackTrace.fromString('#0  f (package:a/a.dart:3:9)'),
      );
      expect(PulseFingerprint.compute(a), PulseFingerprint.compute(b));
    });

    test('falls back to the widget location', () {
      final event = EventFactory.errorEvent(
        errorType: 'AssertionError',
        details: const PulseErrorDetails(location: 'lib/a.dart:1:1'),
      );
      expect(PulseFingerprint.compute(event), 'AssertionError|lib/a.dart:1:1');
    });

    test("falls back to the message's first line, capped", () {
      final long = 'x' * 300;
      expect(
        PulseFingerprint.compute(
          EventFactory.exceptionEvent(
            exceptionType: 'E',
            message: 'first line\nsecond',
          ),
        ),
        'E|first line',
      );
      expect(
        PulseFingerprint.compute(
          EventFactory.exceptionEvent(exceptionType: 'E', message: long),
        ),
        'E|${'x' * PulseFingerprint.maxMessageLength}',
      );
    });

    test('ignores a fingerprint already set', () {
      final event = EventFactory.exceptionEvent(
        exceptionType: 'E',
        message: 'm',
        fingerprint: 'custom',
      );
      expect(PulseFingerprint.compute(event), 'E|m');
    });

    test('returns null for events that are not errors', () {
      expect(PulseFingerprint.compute(EventFactory.customEvent()), isNull);
    });
  });

  group('fingerprint field', () {
    test('round-trips through JSON and is left out when null', () {
      final withOne = EventFactory.errorEvent(fingerprint: 'checkout');
      final json = withOne.toJson();
      expect(json['fingerprint'], 'checkout');
      final read = PulseEvent.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      ) as ErrorEvent;
      expect(read.fingerprint, 'checkout');

      final without = EventFactory.exceptionEvent();
      expect(without.toJson().containsKey('fingerprint'), isFalse);
      expect(
        (PulseEvent.fromJson(without.toJson()) as ExceptionEvent).fingerprint,
        isNull,
      );
    });

    test('rejects a fingerprint that is not a string', () {
      final json = EventFactory.errorEvent().toJson()..['fingerprint'] = 3;
      expect(() => PulseEvent.fromJson(json), throwsFormatException);
    });

    test('is kept by the other copy methods', () {
      final event = EventFactory.exceptionEvent(fingerprint: 'f');
      expect(
        event.copyWithContext(const PulseContext()).fingerprint,
        'f',
      );
      expect(event.copyWithBreadcrumbs(const []).fingerprint, 'f');
      expect(event.copyWithDetails(null).fingerprint, 'f');
      expect(event.copyWithFingerprint(null).fingerprint, isNull);
    });
  });

  group('EventPipeline', () {
    test('fills in the default fingerprint for errors and exceptions',
        () async {
      final transport = CapturingTransport();
      final pipeline = _pipeline(transport);
      await pipeline.process(
        EventFactory.exceptionEvent(
          exceptionType: 'StateError',
          stackTrace: StackTrace.fromString(_appStack),
        ),
      );
      await pipeline.process(
        EventFactory.errorEvent(errorType: 'RangeError', message: 'bad'),
      );
      await pipeline.process(EventFactory.customEvent());
      await pipeline.close();

      expect(
        (transport.captured[0] as ExceptionEvent).fingerprint,
        'StateError|CartPage.build (package:shop/cart_page.dart:42)',
      );
      expect(
          (transport.captured[1] as ErrorEvent).fingerprint, 'RangeError|bad');
      expect(
          transport.captured[2].toJson().containsKey('fingerprint'), isFalse);
    });

    test('keeps a fingerprint set before the pipeline', () async {
      final transport = CapturingTransport();
      final pipeline = _pipeline(transport);
      await pipeline.process(EventFactory.errorEvent(fingerprint: 'mine'));
      await pipeline.close();

      expect((transport.captured.single as ErrorEvent).fingerprint, 'mine');
    });

    test('keeps a fingerprint set by a processor', () async {
      final transport = CapturingTransport();
      final pipeline = _pipeline(transport, processors: [_GroupByType()]);
      await pipeline.process(
        EventFactory.exceptionEvent(exceptionType: 'TimeoutException'),
      );
      await pipeline.close();

      expect(
        (transport.captured.single as ExceptionEvent).fingerprint,
        'timeouts',
      );
    });

    test('computes the default from the sanitized event', () async {
      final transport = CapturingTransport();
      final pipeline = _pipeline(transport, sanitizer: _RedactMessage());
      await pipeline.process(
        EventFactory.exceptionEvent(exceptionType: 'E', message: 'secret'),
      );
      await pipeline.close();

      expect(
        (transport.captured.single as ExceptionEvent).fingerprint,
        'E|[redacted]',
      );
    });

    test('runs redaction patterns over a fingerprint set by the caller',
        () async {
      final transport = CapturingTransport();
      final pipeline = _pipeline(
        transport,
        sanitizer: DefaultSanitizer(
          config: PulseSanitizationConfig(
            stringRedactionPatterns: [RegExp(r'\S+@\S+')],
          ),
        ),
      );
      await pipeline.process(
        EventFactory.errorEvent(fingerprint: 'login jo@example.com'),
      );
      await pipeline.close();

      final fingerprint =
          (transport.captured.single as ErrorEvent).fingerprint!;
      expect(fingerprint, isNot(contains('jo@example.com')));
      expect(fingerprint, startsWith('login '));
    });
  });
}

final class _GroupByType implements EventProcessor {
  @override
  PulseEvent? process(PulseEvent event) => switch (event) {
        ExceptionEvent(exceptionType: 'TimeoutException') =>
          event.copyWithFingerprint('timeouts'),
        _ => event,
      };
}

final class _RedactMessage implements PulseSanitizer {
  @override
  PulseEvent sanitize(PulseEvent event) => switch (event) {
        ExceptionEvent() => ExceptionEvent(
            id: event.id,
            timestamp: event.timestamp,
            sdkVersion: event.sdkVersion,
            appVersion: event.appVersion,
            environment: event.environment,
            platform: event.platform,
            context: event.context,
            exceptionType: event.exceptionType,
            message: '[redacted]',
            breadcrumbs: event.breadcrumbs,
            handled: event.handled,
          ),
        _ => event,
      };
}
