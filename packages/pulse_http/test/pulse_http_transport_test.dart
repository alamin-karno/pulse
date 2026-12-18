import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pulse_dev/pulse_dev.dart';
import 'package:pulse_http/pulse_http.dart';
import 'package:test/test.dart';

CustomEvent _event({Map<String, dynamic> properties = const {}}) => CustomEvent(
      id: 'evt-1',
      timestamp: DateTime.utc(2024, 6, 15),
      sdkVersion: kPulseSdkVersion,
      appVersion: null,
      environment: 'test',
      platform: PulsePlatform.dart,
      context: PulseContext.empty,
      name: 'checkout',
      properties: properties,
    );

/// Records events reaching the pipeline's transport.
final class _RecordingTransport implements PulseTransport {
  final List<PulseEvent> events = [];

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    events.add(event);
    return PulseTransportResult.success;
  }

  @override
  Future<void> close() async {}
}

void main() {
  final endpoint = Uri.parse('https://ingest.example.com/pulse');

  test('POSTs the event as JSON with the configured headers', () async {
    late http.Request captured;
    final transport = PulseHttpTransport(
      endpoint: endpoint,
      headers: {'Authorization': 'Bearer t'},
      client: MockClient((request) async {
        captured = request;
        return http.Response('', 202);
      }),
    );

    final event = _event(properties: {'items': 2});
    expect(await transport.send(event), PulseTransportResult.success);
    expect(captured.method, 'POST');
    expect(captured.url, endpoint);
    expect(captured.headers['Authorization'], 'Bearer t');
    expect(captured.headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(captured.body), event.toJson());
  });

  test('a custom encode shapes the body', () async {
    late String body;
    final transport = PulseHttpTransport(
      endpoint: endpoint,
      encode: (e) => {
        'events': [e.toJson()],
      },
      client: MockClient((request) async {
        body = request.body;
        return http.Response('', 200);
      }),
    );
    await transport.send(_event());
    expect((jsonDecode(body) as Map)['events'], hasLength(1));
  });

  group('maps the response to a queue result', () {
    final cases = {
      200: PulseTransportResult.success,
      204: PulseTransportResult.success,
      301: PulseTransportResult.permanentFailure,
      400: PulseTransportResult.permanentFailure,
      401: PulseTransportResult.permanentFailure,
      404: PulseTransportResult.permanentFailure,
      408: PulseTransportResult.retryableFailure,
      413: PulseTransportResult.permanentFailure,
      429: PulseTransportResult.retryableFailure,
      500: PulseTransportResult.retryableFailure,
      503: PulseTransportResult.retryableFailure,
    };
    for (final entry in cases.entries) {
      test('${entry.key} → ${entry.value.name}', () async {
        final transport = PulseHttpTransport(
          endpoint: endpoint,
          client: MockClient((_) async => http.Response('', entry.key)),
        );
        expect(await transport.send(_event()), entry.value);
        expect(PulseHttpTransport.resultForStatus(entry.key), entry.value);
      });
    }
  });

  test('a network error is retryable and never thrown', () async {
    final transport = PulseHttpTransport(
      endpoint: endpoint,
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(
        await transport.send(_event()), PulseTransportResult.retryableFailure);
  });

  test('a timeout is retryable', () async {
    final transport = PulseHttpTransport(
      endpoint: endpoint,
      timeout: const Duration(milliseconds: 20),
      client: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('', 200);
      }),
    );
    expect(
        await transport.send(_event()), PulseTransportResult.retryableFailure);
  });

  test('an event that cannot be encoded is a permanent failure', () async {
    var calls = 0;
    final transport = PulseHttpTransport(
      endpoint: endpoint,
      client: MockClient((_) async {
        calls++;
        return http.Response('', 200);
      }),
    );
    final result = await transport.send(
      _event(properties: {'when': DateTime(2024)}),
    );
    expect(result, PulseTransportResult.permanentFailure);
    expect(calls, 0);

    final throwingEncode = PulseHttpTransport(
      endpoint: endpoint,
      encode: (_) => throw StateError('bad encoder'),
      client: MockClient((_) async => http.Response('', 200)),
    );
    expect(
      await throwingEncode.send(_event()),
      PulseTransportResult.permanentFailure,
    );
  });

  test('does not capture its own requests through a PulseHttpClient', () async {
    final recorder = _RecordingTransport();
    final config = PulseConfig(dsn: 'test', transport: recorder);
    final pipeline = EventPipeline.fromConfig(config);
    final observer = PulseNetworkObserver(
      config: config,
      pipeline: pipeline,
      platform: PulsePlatform.dart,
      context: const PulseContext(),
    );
    var requests = 0;
    final captured = PulseHttpClient(
      MockClient((_) async {
        requests++;
        return http.Response('', 200);
      }),
      observer: observer,
    );

    final transport = PulseHttpTransport(endpoint: endpoint, client: captured);
    expect(await transport.send(_event()), PulseTransportResult.success);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(requests, 1);
    expect(recorder.events.whereType<NetworkEvent>(), isEmpty);
    await pipeline.close();
  });

  group('close', () {
    test('closes a client it created, and is idempotent', () async {
      final transport = PulseHttpTransport(endpoint: endpoint);
      await transport.close();
      await transport.close();
      expect(
        await transport.send(_event()),
        PulseTransportResult.retryableFailure,
      );
    });

    test('leaves a client that was passed in open', () async {
      var closed = false;
      final client = _CloseTrackingClient(() => closed = true);
      final transport = PulseHttpTransport(endpoint: endpoint, client: client);
      await transport.close();
      expect(closed, isFalse);
    });
  });
}

final class _CloseTrackingClient extends http.BaseClient {
  _CloseTrackingClient(this.onClose);

  final void Function() onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(const Stream.empty(), 200);

  @override
  void close() => onClose();
}
