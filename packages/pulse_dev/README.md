# pulse_dev

[![pub.dev](https://img.shields.io/pub/v/pulse_dev.svg?label=pulse_dev)](https://pub.dev/packages/pulse_dev)
[![CI](https://github.com/alamin-karno/pulse/actions/workflows/ci.yml/badge.svg)](https://github.com/alamin-karno/pulse/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

Pure Dart core for the **[Pulse](https://github.com/alamin-karno/pulse) Developer Intelligence SDK**.

`pulse_dev` is Flutter-free and works in any Dart project — Flutter apps, CLI tools, or
server-side Dart. It provides the event model, processing pipeline, privacy engine, network
observer, performance instrumentation, and offline storage — all behind clean, replaceable interfaces.

For Flutter applications, use [`pulse_dev_flutter`](https://pub.dev/packages/pulse_dev_flutter)
which builds on this package and provides the `Pulse` static API.

---

## Features

- 📦 **Typed event model** — `ErrorEvent`, `ExceptionEvent`, `BreadcrumbEvent`, `CustomEvent`, `NetworkEvent`, `TransactionEvent`
- 🔀 **Composable pipeline** — pluggable `EventProcessor` chain → sanitizer → transport
- 🧩 **Error grouping** — every error and exception carries a `fingerprint` (type + first app stack frame), so any transport or backend can group repeats
- 🔒 **Privacy-first sanitization** — recursive PII redaction for 20+ sensitive key patterns out of the box
- 🌐 **Network monitoring** — framework-agnostic `PulseNetworkObserver`; adapters for `dio` and `package:http` sold separately
- ⚡ **Performance tracking** — transactions, spans, and slow operation detection
- 💾 **Offline queue** — FIFO event queue that retries with exponential backoff and drops breadcrumbs before errors when full
- 🔌 **Pluggable transport** — `ConsoleTransport` for development, `PulseHttpTransport` (in `pulse_http`) for any JSON endpoint, or implement `PulseTransport` to send events anywhere
- 🧪 **Fully testable** — injectable `Clock`, `IdGenerator`, `PulseTransport`, and `PulseStorage`

---

## Installation

```yaml
dependencies:
  pulse_dev: ^0.3.0
```

For Flutter projects, use `pulse_dev_flutter` instead — it re-exports everything from this package.

---

## Quick Start (pure Dart)

```dart
import 'package:pulse_dev/pulse_dev.dart';

final config = PulseConfig(
  dsn: 'https://key@ingest.example.com/1',
  environment: 'production',
  release: '1.0.0',
  transport: MyHttpTransport(),
);

final pipeline = EventPipeline.fromConfig(config);

try {
  await riskyOperation();
} catch (e, st) {
  await pipeline.process(ExceptionEvent(
    id: const UuidGenerator().newId(),
    timestamp: const SystemClock().now(),
    sdkVersion: kPulseSdkVersion,
    appVersion: config.release,
    environment: config.environment,
    platform: PulsePlatform.dart,
    context: PulseContext.empty,
    exceptionType: e.runtimeType.toString(),
    message: e.toString(),
    stackTrace: st.toString(),
    breadcrumbs: const [],
    handled: true,
  ));
}
```

---

## Built-in Transports

Without a transport, events are captured but go nowhere (`NoOpTransport`).
Two ready-made transports ship with Pulse:

- **`ConsoleTransport`** (this package) prints a one-line summary of each event,
  useful while setting Pulse up. Pass `includeJson: true` to also print the full
  event, and `output:` to redirect the lines (in Flutter, `debugPrint`).

  ```dart
  PulseConfig(dsn: '...', transport: const ConsoleTransport())
  ```

- **`PulseHttpTransport`** (in [`pulse_http`](https://pub.dev/packages/pulse_http))
  POSTs each event as JSON to an endpoint you choose, and tells the queue
  whether to retry from the response status.

---

## Custom Transport

Implement `PulseTransport` to deliver events anywhere else:

```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:pulse_dev/pulse_dev.dart';

final class MyHttpTransport implements PulseTransport {
  final Uri _endpoint;
  final String _apiKey;

  MyHttpTransport({required Uri endpoint, required String apiKey})
      : _endpoint = endpoint,
        _apiKey = apiKey;

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    try {
      final response = await http.post(
        _endpoint,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_apiKey',
        },
        body: jsonEncode(event.toJson()),
      );
      if (response.statusCode == 429 || response.statusCode >= 500) {
        return PulseTransportResult.retryableFailure;
      }
      if (response.statusCode >= 400) {
        return PulseTransportResult.permanentFailure;
      }
      return PulseTransportResult.success;
    } catch (_) {
      return PulseTransportResult.retryableFailure;
    }
  }

  @override
  Future<void> close() async {}
}
```

---

## Reading Events Back

`toJson()` has a matching `PulseEvent.fromJson`, which returns the right
subtype for the stored `type`. Use it to read events you saved yourself, for
example in a custom `PulseStorage` or a transport that buffers to disk:

```dart
final json = jsonEncode(event.toJson());

// Later:
final restored = PulseEvent.fromJson(jsonDecode(json) as Map<String, dynamic>);

// Skips corrupt or unknown records instead of throwing:
final maybe = PulseEvent.tryFromJson(jsonDecode(json));
```

`fromJson` throws a `FormatException` naming the bad field. Durations keep
whole milliseconds, and stack traces come back as `StackTrace.fromString`.

---

## Persistent Offline Storage

By default the queue is in memory, so events that haven't been sent are lost
when the app exits. `FilePulseStorage` keeps them in a file instead, and Pulse
sends whatever is left from the last run when it starts:

```dart
PulseConfig(
  dsn: '...',
  transport: MyHttpTransport(...),
  storage: FilePulseStorage(directory: '/path/to/app/data/pulse'),
)
```

- You choose the directory; it's created on first write. In Flutter, use one
  from `path_provider` (see the `pulse_dev_flutter` README).
- Only sanitized events are stored. Lines that can't be read back are skipped.
- The file is capped by `maxBytes` (default 1 MiB), dropping the oldest events
  first; `PulseConfig.maxQueueSize` still caps the number of events.
- It never throws: if the disk fails, events stay in memory for that run.
- On the web there is no file system: `FilePulseStorage.isSupported` is
  `false` and events are kept in memory only.

---

## Custom Sanitizer

Override sensitive data redaction for your organisation's needs:

```dart
import 'package:pulse_dev/pulse_dev.dart';

final class MyOrgSanitizer extends DefaultSanitizer {
  MyOrgSanitizer()
      : super(
          config: const PulseSanitizationConfig(
            additionalRedactedKeys: {
              'employee_id',
              'internal_project_code',
              'client_secret',
            },
          ),
        );
}
```

---

## Custom Event Processor

Enrich or filter events before transport:

```dart
import 'package:pulse_dev/pulse_dev.dart';

final class EnvironmentTagProcessor implements EventProcessor {
  final String region;

  const EnvironmentTagProcessor({required this.region});

  @override
  PulseEvent? process(PulseEvent event) {
    if (event is CustomEvent) {
      return CustomEvent(
        // copy fields and add region tag
        properties: {...event.properties, 'region': region},
        // ... other fields
      );
    }
    return event; // pass-through for other event types
  }
}
```

---

## Error Grouping

Every `ErrorEvent` and `ExceptionEvent` that leaves the pipeline has a
`fingerprint`: a key shared by events caused by the same problem. By default it
is the type plus the first stack frame from app code, for example
`StateError|CartPage.build (package:shop/cart_page.dart:42)`. Without an app
frame it falls back to the culprit widget's location, then to the message's
first line. The default is computed after sanitization; `PulseFingerprint.compute`
gives the same key for an event that has none.

To group differently, set the fingerprint before the pipeline runs, from a
processor:

```dart
final class GroupTimeouts implements EventProcessor {
  @override
  PulseEvent? process(PulseEvent event) => switch (event) {
        ExceptionEvent(exceptionType: 'TimeoutException') =>
          event.copyWithFingerprint('timeouts'),
        _ => event,
      };
}
```

or, in Flutter, with `Pulse.captureException(e, stackTrace: st, fingerprint: 'timeouts')`.
A fingerprint you set is kept; `DefaultSanitizer` runs its
`stringRedactionPatterns` over it.

---

## Network Monitoring

```dart
import 'package:pulse_dev/pulse_dev.dart';

final observer = PulseNetworkObserver(
  pipeline: pipeline,
  config: PulseNetworkConfig(
    enabled: true,
    captureHeaders: false,          // never capture headers by default
    captureBody: false,             // never capture body by default
    redactQueryParameters: const {'token', 'api_key'},
  ),
);

// Use with an HTTP adapter:
// - package:pulse_http → PulseHttpClient
// - package:pulse_dio  → PulseDioInterceptor
```

When headers or bodies are captured, `DefaultSanitizer` redacts them like any
other payload: headers listed in `PulseSanitizationConfig.redactedHeaders`
(`authorization`, `cookie`, `set-cookie`, `x-api-key` by default) or whose
names match a sensitive key pattern, and sensitive fields in map, list, JSON
and form-encoded bodies.

---

## Performance Tracking

```dart
import 'package:pulse_dev/pulse_dev.dart';

final transaction = pipeline.startTransaction('checkout_flow');

try {
  final span = transaction.startSpan('validate_cart');
  await validateCart();
  span.finish();

  final paySpan = transaction.startSpan('process_payment');
  await processPayment();
  paySpan.finish();

  transaction.finish(status: 'ok');
} catch (e, st) {
  transaction.finish(status: 'error', error: e);
  rethrow;
}
```

---

## Configuration Reference

```dart
PulseConfig(
  dsn: 'https://key@ingest.example.com/1',   // required
  environment: 'staging',                     // default: 'production'
  release: '2.0.0+42',                        // app version string
  debug: true,                                // verbose SDK logging
  enabled: true,                              // global kill-switch
  sampleRate: 0.25,                           // drop 75% of events (0.0–1.0)
  maxBreadcrumbs: 50,                         // breadcrumb ring buffer size
  transport: MyHttpTransport(),               // your delivery implementation
  sanitizer: MyOrgSanitizer(),               // custom privacy sanitization
  logger: MyDebugLogger(),                    // custom SDK-internal logging
  processors: [EnvironmentTagProcessor()],   // event enrichment chain
  network: PulseNetworkConfig(...),           // network monitoring options
  performance: PulsePerformanceConfig(...),   // performance monitoring options
  sanitization: PulseSanitizationConfig(...), // sanitization options
)
```

---

## Related Packages

| Package | Description |
|---------|-------------|
| [`pulse_dev_flutter`](https://pub.dev/packages/pulse_dev_flutter) | Flutter integration — `Pulse` static API, error hooks, debug inspector |
| [`pulse_http`](https://pub.dev/packages/pulse_http) | `package:http` network adapter |
| [`pulse_dio`](https://pub.dev/packages/pulse_dio) | `package:dio` network interceptor |

---

## Contributing

See [CONTRIBUTING.md](https://github.com/alamin-karno/pulse/blob/main/CONTRIBUTING.md).

## License

MIT — see [LICENSE](LICENSE).
