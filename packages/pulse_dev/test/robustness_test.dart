// Regression tests for the 0.3.0 robustness fixes (docs/1.0-readiness.md,
// section A).
import 'dart:async';

import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import 'helpers/event_factory.dart';

EventQueue _queue(
  PulseTransport transport, {
  PulseStorage? storage,
  Clock clock = const SystemClock(),
  int maxQueueSize = 100,
}) =>
    EventQueue(
      storage: storage ?? InMemoryPulseStorage(),
      transport: transport,
      logger: const NoOpLogger(),
      clock: clock,
      maxQueueSize: maxQueueSize,
    );

void main() {
  group('EventPipeline processors (A8)', () {
    test('a throwing processor keeps the changes of earlier processors',
        () async {
      final transport = CapturingTransport();
      final pipeline = EventPipeline(
        processors: [_Rename('redacted'), ThrowingProcessor()],
        sanitizer: const DefaultSanitizer(),
        queue: _queue(transport),
        logger: const NoOpLogger(),
      );

      await pipeline.process(EventFactory.customEvent(name: 'secret'));
      await pipeline.close();

      expect((transport.captured.single as CustomEvent).name, 'redacted');
    });
  });

  group('EventQueue (A9)', () {
    test('events stored while a flush runs are sent without a new event',
        () async {
      final transport = _GatedTransport();
      final queue = _queue(transport);

      await queue.enqueue(EventFactory.customEvent(name: 'first'));
      // The first send is now waiting on the gate; this one lands in storage
      // after the running flush took its snapshot.
      await queue.enqueue(EventFactory.customEvent(name: 'second'));
      transport.open();
      await _settle();

      expect(
        transport.sent.map((e) => (e as CustomEvent).name),
        ['first', 'second'],
      );
    });

    test('retries by itself when the backoff ends', () async {
      final transport = _FailOnceTransport();
      final queue = _queue(transport);

      await queue.enqueue(EventFactory.customEvent());
      await _settle();
      expect(transport.attempts, 1);

      // Backoff after the first failure is one second.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(transport.attempts, 2);
      expect(transport.delivered, hasLength(1));
      await queue.close();
    });

    test('close() waits for a running flush and sends nothing twice', () async {
      final transport = _GatedTransport();
      final queue = _queue(transport);

      await queue.enqueue(EventFactory.customEvent(name: 'a'));
      await queue.enqueue(EventFactory.customEvent(name: 'b'));
      final closing = queue.close();
      transport.open();
      await closing;

      final names = transport.sent.map((e) => (e as CustomEvent).name);
      expect(names, ['a', 'b']);
      expect(transport.closed, isTrue);
    });

    test('drops breadcrumbs before other events when over capacity', () async {
      final storage = InMemoryPulseStorage();
      final queue =
          _queue(_NeverTransport(), storage: storage, maxQueueSize: 3);

      await queue.enqueue(EventFactory.exceptionEvent(id: 'error'));
      for (var i = 0; i < 5; i++) {
        await queue.enqueue(EventFactory.breadcrumbEvent(id: 'crumb$i'));
      }

      final ids = (await storage.retrieveAll()).map((e) => e.id);
      expect(ids, contains('error'));
      expect(ids, hasLength(3));
      // No close(): the transport never answers, so close() would wait.
    });

    test('a transport that throws on close does not reach the caller',
        () async {
      final queue = _queue(_ThrowOnCloseTransport());
      await expectLater(queue.close(), completes);
    });
  });

  group('PulseNetworkObserver (A5, A13)', () {
    PulseNetworkObserver observer(
      PulseTransport transport, {
      PulseNetworkConfig network = const PulseNetworkConfig(),
      PulseSanitizationConfig sanitization = const PulseSanitizationConfig(),
      PulseContext Function()? contextProvider,
    }) {
      final config = PulseConfig(
        dsn: 'unused',
        transport: transport,
        network: network,
        sanitization: sanitization,
      );
      return PulseNetworkObserver(
        config: config,
        pipeline: EventPipeline.fromConfig(config),
        platform: PulsePlatform.dart,
        context: const PulseContext(),
        contextProvider: contextProvider,
      );
    }

    test('capture never throws, even when the context provider does', () {
      final o = observer(
        CapturingTransport(),
        contextProvider: () => throw StateError('boom'),
      );
      expect(
        () => o.capture(
          method: 'GET',
          url: 'https://example.com',
          duration: Duration.zero,
          success: true,
        ),
        returnsNormally,
      );
    });

    test(
        'query redaction matches configured keys case-insensitively and '
        'uses the configured placeholder', () async {
      final transport = CapturingTransport();
      observer(
        transport,
        network: const PulseNetworkConfig(redactQueryParameters: {'apiKey'}),
        sanitization: const PulseSanitizationConfig(redactedValue: 'xxx'),
      ).capture(
        method: 'GET',
        url: 'https://example.com/a?apikey=1&APIKEY=2&page=3',
        duration: Duration.zero,
        success: true,
      );
      await _settle();

      final url = Uri.parse((transport.captured.single as NetworkEvent).url);
      expect(url.queryParameters['apikey'], 'xxx');
      expect(url.queryParameters['APIKEY'], 'xxx');
      expect(url.queryParameters['page'], '3');
    });
  });

  group('DefaultSanitizer transactions (A12)', () {
    test('runs string patterns over transaction and span names', () {
      final sanitizer = DefaultSanitizer(
        config: PulseSanitizationConfig(
          stringRedactionPatterns: [RegExp(r'\d{3,}')],
        ),
      );
      final event = TransactionEvent(
        id: 't',
        timestamp: DateTime.utc(2026),
        sdkVersion: kPulseSdkVersion,
        appVersion: null,
        environment: 'test',
        platform: 'dart',
        context: const PulseContext(),
        name: 'load user 12345',
        duration: const Duration(milliseconds: 5),
        spans: [
          PulseSpan(name: 'GET /orders/987', startTime: DateTime.utc(2026)),
          PulseSpan(name: 'parse', startTime: DateTime.utc(2026)),
        ],
      );

      final sanitized = sanitizer.sanitize(event) as TransactionEvent;

      expect(sanitized.name, 'load user [REDACTED]');
      expect(sanitized.spans.map((s) => s.name), [
        'GET /orders/[REDACTED]',
        'parse',
      ]);
      expect(sanitized.duration, event.duration);
    });

    test('returns the same event when nothing matches', () {
      final event = TransactionEvent(
        id: 't',
        timestamp: DateTime.utc(2026),
        sdkVersion: kPulseSdkVersion,
        appVersion: null,
        environment: 'test',
        platform: 'dart',
        context: const PulseContext(),
        name: 'load',
        duration: Duration.zero,
      );
      final sanitizer = DefaultSanitizer(
        config: PulseSanitizationConfig(stringRedactionPatterns: [RegExp('x')]),
      );
      expect(identical(sanitizer.sanitize(event), event), isTrue);
    });
  });
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

final class _Rename implements EventProcessor {
  _Rename(this.name);

  final String name;

  @override
  PulseEvent? process(PulseEvent event) => event is CustomEvent
      ? CustomEvent(
          id: event.id,
          timestamp: event.timestamp,
          sdkVersion: event.sdkVersion,
          appVersion: event.appVersion,
          environment: event.environment,
          platform: event.platform,
          context: event.context,
          name: name,
          properties: event.properties,
        )
      : event;
}

/// Holds every send until [open] is called.
final class _GatedTransport implements PulseTransport {
  final List<PulseEvent> sent = [];
  final Completer<void> _gate = Completer<void>();
  bool closed = false;

  void open() => _gate.complete();

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    await _gate.future;
    sent.add(event);
    return PulseTransportResult.success;
  }

  @override
  Future<void> close() async => closed = true;
}

final class _FailOnceTransport implements PulseTransport {
  int attempts = 0;
  final List<PulseEvent> delivered = [];

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    attempts++;
    if (attempts == 1) return PulseTransportResult.retryableFailure;
    delivered.add(event);
    return PulseTransportResult.success;
  }

  @override
  Future<void> close() async {}
}

/// Never completes a send, so events stay in storage.
final class _NeverTransport implements PulseTransport {
  @override
  Future<PulseTransportResult> send(PulseEvent event) =>
      Completer<PulseTransportResult>().future;

  @override
  Future<void> close() async {}
}

final class _ThrowOnCloseTransport implements PulseTransport {
  @override
  Future<PulseTransportResult> send(PulseEvent event) async =>
      PulseTransportResult.success;

  @override
  Future<void> close() => throw StateError('close failed');
}
