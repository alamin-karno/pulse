import 'dart:convert';

import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

void main() {
  late List<String> lines;
  late ConsoleTransport transport;

  setUp(() {
    lines = [];
    transport = ConsoleTransport(output: lines.add);
  });

  test('prints one summary line per event and reports success', () async {
    final result = await transport.send(
      EventFactory.exceptionEvent(
        exceptionType: 'FormatException',
        message: 'Unexpected character\nat line 2',
      ),
    );
    expect(result, PulseTransportResult.success);
    expect(lines, [
      '[Pulse] exception FormatException: Unexpected character … (handled)',
    ]);
  });

  test('summarizes every event type', () {
    final start = DateTime.utc(2024);
    final summaries = [
      EventFactory.errorEvent(errorType: 'StateError', message: 'bad'),
      EventFactory.exceptionEvent(handled: false),
      EventFactory.breadcrumbEvent(
        message: '/home → /cart',
        category: 'navigation',
      ),
      EventFactory.breadcrumbEvent(message: 'tap', category: null),
      EventFactory.customEvent(name: 'checkout', properties: {'items': 2}),
      EventFactory.customEvent(name: 'opened'),
      EventFactory.networkEvent(method: 'GET', url: 'https://a.test/x'),
      EventFactory.networkEvent(statusCode: null),
      TransactionEvent(
        id: 't',
        timestamp: start,
        sdkVersion: kPulseSdkVersion,
        appVersion: null,
        environment: 'test',
        platform: PulsePlatform.dart,
        context: PulseContext.empty,
        name: 'load',
        duration: const Duration(milliseconds: 350),
        spans: [PulseSpan(name: 's', startTime: start)],
      ),
    ].map(ConsoleTransport.summarize).toList();

    expect(summaries, [
      'error StateError: bad',
      'exception TestException: Test exception message',
      'breadcrumb [info] navigation: /home → /cart',
      'breadcrumb [info] tap',
      'custom checkout {items: 2}',
      'custom opened',
      'network GET https://a.test/x → 200 (120 ms)',
      'network POST https://api.example.com/login → failed (120 ms)',
      'transaction load ok (350 ms, 1 spans)',
    ]);
  });

  test('includeJson prints the full event after the summary', () async {
    final event = EventFactory.customEvent(properties: {'a': 1});
    await ConsoleTransport(output: lines.add, includeJson: true, prefix: '>')
        .send(event);
    expect(lines, hasLength(2));
    expect(lines.first, startsWith('> custom'));
    expect(jsonDecode(lines.last), event.toJson());
  });

  test('never throws, even if output or encoding fails', () async {
    final failing = ConsoleTransport(
      output: (_) => throw StateError('console gone'),
    );
    expect(
      await failing.send(EventFactory.customEvent()),
      PulseTransportResult.success,
    );

    final unencodable = EventFactory.customEvent(
      properties: {'when': DateTime(2024)},
    );
    expect(
      await ConsoleTransport(output: lines.add, includeJson: true)
          .send(unencodable),
      PulseTransportResult.success,
    );
    expect(lines, hasLength(1)); // the summary still printed
  });

  test('close is idempotent', () async {
    await transport.close();
    await transport.close();
  });
}
