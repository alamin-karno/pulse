part of '../pulse_http.dart';

/// A [PulseTransport] that POSTs each event as JSON to an HTTP endpoint you
/// choose.
///
/// Pulse has no backend of its own: point this at your own ingestion
/// service, a log collector, or any endpoint that accepts JSON.
///
/// ```dart
/// PulseConfig(
///   dsn: '...',
///   transport: PulseHttpTransport(
///     endpoint: Uri.parse('https://logs.example.com/pulse'),
///     headers: {'Authorization': 'Bearer $token'},
///   ),
/// )
/// ```
///
/// ## Delivery
///
/// Each event is sent as one request, with a body of
/// `jsonEncode(encode(event))` (by default `event.toJson()`) and
/// `Content-Type: application/json`. The response decides what the queue
/// does with the event:
///
/// | Response | Result | The queue… |
/// |----------|--------|------------|
/// | 2xx | `success` | removes the event |
/// | 408, 429, 5xx, timeout, network error | `retryableFailure` | keeps it and backs off |
/// | any other status, or an unencodable event | `permanentFailure` | drops it |
///
/// Retries and backoff are handled by the queue, not here. Pair this with
/// `FilePulseStorage` so events waiting for a retry survive a restart.
///
/// ## No feedback loop
///
/// The transport's own requests are never captured as [NetworkEvent]s. If
/// [client] is a [PulseHttpClient], the plain client inside it is used, so
/// sending an event can't produce another event.
final class PulseHttpTransport implements PulseTransport {
  /// Creates a transport that sends events to [endpoint].
  ///
  /// - [headers] are added to every request (for example an API key). They
  ///   are sent as given and are never captured or sanitized by Pulse.
  /// - [timeout] limits each request (default 10 seconds); a timeout is a
  ///   retryable failure.
  /// - [encode] builds the JSON body for an event (default `toJson`), for
  ///   endpoints that expect a different shape.
  /// - [client] is the HTTP client to use. When omitted, the transport
  ///   creates one and closes it in [close]; a client you pass is never
  ///   closed by the transport.
  PulseHttpTransport({
    required this.endpoint,
    Map<String, String> headers = const {},
    this.timeout = const Duration(seconds: 10),
    Object? Function(PulseEvent event)? encode,
    http.Client? client,
  })  : headers = Map.unmodifiable(headers),
        _encode = encode ?? _toJson,
        _client = _unwrap(client) ?? http.Client(),
        _ownsClient = client == null;

  /// Where events are sent.
  final Uri endpoint;

  /// Extra headers sent with every request.
  final Map<String, String> headers;

  /// The time limit for each request.
  final Duration timeout;

  final Object? Function(PulseEvent event) _encode;
  final http.Client _client;
  final bool _ownsClient;
  bool _closed = false;

  static Object? _toJson(PulseEvent event) => event.toJson();

  static http.Client? _unwrap(http.Client? client) =>
      client is PulseHttpClient ? client._inner : client;

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    if (_closed) return PulseTransportResult.retryableFailure;

    final String body;
    try {
      body = jsonEncode(_encode(event));
    } on Object {
      // The event (or a custom encode) can't produce JSON; retrying won't
      // change that.
      return PulseTransportResult.permanentFailure;
    }

    try {
      final response = await _client
          .post(
            endpoint,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              ...headers,
            },
            body: body,
          )
          .timeout(timeout);
      return resultForStatus(response.statusCode);
    } on Object {
      // Timeouts, DNS and connection errors: the endpoint may be reachable
      // later.
      return PulseTransportResult.retryableFailure;
    }
  }

  /// Maps an HTTP status code to the queue's delivery result.
  ///
  /// 2xx is success; 408, 429 and 5xx are retryable; everything else is
  /// permanent.
  static PulseTransportResult resultForStatus(int statusCode) {
    if (statusCode >= 200 && statusCode < 300) {
      return PulseTransportResult.success;
    }
    if (statusCode == 408 || statusCode == 429 || statusCode >= 500) {
      return PulseTransportResult.retryableFailure;
    }
    return PulseTransportResult.permanentFailure;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) _client.close();
  }
}
