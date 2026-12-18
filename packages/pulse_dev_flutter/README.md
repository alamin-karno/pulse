# pulse_dev_flutter

[![pub.dev](https://img.shields.io/pub/v/pulse_dev_flutter.svg?label=pulse_dev_flutter)](https://pub.dev/packages/pulse_dev_flutter)
[![CI](https://github.com/alamin-karno/pulse/actions/workflows/ci.yml/badge.svg)](https://github.com/alamin-karno/pulse/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

Flutter integration for the **[Pulse](https://github.com/alamin-karno/pulse) Developer Intelligence SDK**.

`pulse_dev_flutter` wraps the pure Dart [`pulse_dev`](https://pub.dev/packages/pulse_dev) core
and exposes the `Pulse` static façade — the single entry point for all SDK features in a Flutter app.

---

## Features

- 🚨 **Automatic error capture** — hooks `FlutterError.onError` and `runZonedGuarded` without breaking existing handlers; Flutter errors record the culprit widget and its location
- 🍞 **Breadcrumbs** — record navigation, user actions, and custom context before a crash
- 🧭 **Navigation & lifecycle** — `PulseNavigatorObserver` records route changes and attaches the current screen to every event; app lifecycle changes are recorded automatically
- 📝 **Logs** — `Pulse.log` records lazy, level-filtered log lines as breadcrumbs; optional `debugPrint` capture
- 🏷️ **Tags & user** — `Pulse.setTag` / `Pulse.setUser` attach scope to every event
- 📊 **Custom event tracking** — track any event with typed properties
- 🌐 **Network monitoring** — pairs with [`pulse_http`](https://pub.dev/packages/pulse_http) or [`pulse_dio`](https://pub.dev/packages/pulse_dio)
- ⚡ **Performance transactions** — measure startup, screen loads, and async operations
- 💾 **Offline queue** — events survive connectivity loss and are retried automatically
- 🔍 **In-app Debug Inspector** — floating overlay to inspect events live in development
- 🔒 **Privacy-first** — sanitization runs before every transport call; cannot be bypassed

---

## Installation

```yaml
dependencies:
  pulse_dev_flutter: ^0.2.0
```

---

## Quick Start

### 1. Initialize in `main.dart`

```dart
import 'package:flutter/material.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Pulse.initialize(
    PulseConfig(
      dsn: 'https://your-key@ingest.example.com/your-project-id',
      environment: 'production',
      release: '1.0.0+1',
      // Where events go. ConsoleTransport prints them while you set things
      // up; see pulse_http's PulseHttpTransport to send them to an endpoint.
      transport: ConsoleTransport(output: debugPrint),
    ),
  );

  // Wraps runApp in a zone that captures all unhandled async errors
  Pulse.run(() => runApp(const MyApp()));
}
```

### 2. Capture exceptions manually

```dart
try {
  await loadUserProfile();
} catch (e, stackTrace) {
  Pulse.captureException(e, stackTrace: stackTrace);
}
```

Errors captured automatically carry `details`. A Flutter framework error records:
- the reporting library;
- what the framework was doing (`building CartPage(dirty)`);
- in debug builds, the widget that caused it and where that widget was created.

```json
"details": {
  "source": "flutter",
  "library": "widgets library",
  "context": "building CartPage(dirty)",
  "widget": "CartPage",
  "location": "lib/cart_page.dart:42:7"
}
```

- **Location:** cut to the project-relative path, so absolute paths (which can
  contain a user name) never leave the device. It's only available in debug
  builds, which track widget creation.
- **Privacy:** `context` and `widget` can contain app text, so they go through
  `stringRedactionPatterns` and are capped at 300 characters.
- **Zone errors:** errors caught by `Pulse.run` carry `"source": "zone"`.
- **Silent errors:** errors Flutter marks as silent (for example some image
  loading failures) become `flutter.error` warning breadcrumbs instead of error
  events. Set `PulseConfig.silentFlutterErrors` to `capture` or `ignore` to
  change that.

### 3. Add breadcrumbs

```dart
Pulse.addBreadcrumb(
  'User tapped checkout',
  category: 'ui.action',
  data: {'screen': 'CartScreen', 'item_count': 3},
);
```

Log lines are breadcrumbs too (category `log`). The message is a closure, run
only when the log is kept, so expensive strings cost nothing when filtered out:

```dart
Pulse.log(() => 'Loaded ${items.length} items', name: 'cart');
Pulse.log(
  () => 'Payment failed',
  level: BreadcrumbLevel.error,
  error: e,
  stackTrace: st,
);
```

- `PulseConfig.minLogLevel` (default `info`) drops lower levels without
  evaluating the closure.
- Messages, error text and stack traces are each capped at 1000 characters.
- Logs are sanitized like other breadcrumbs. The message is free text, so
  only `stringRedactionPatterns` apply to it; don't log secrets.
- `PulseConfig.captureDebugPrint: true` also records every `debugPrint` line
  (logger name `debugPrint`). The original `debugPrint` still runs and is
  restored on `Pulse.close()`. It's off by default because chatty output can
  push other breadcrumbs out of the buffer.

Using `package:logging`? Forward its records, with no extra dependency:

```dart
Logger.root.onRecord.listen((record) {
  Pulse.log(
    () => record.message,
    name: record.loggerName,
    level: switch (record.level.value) {
      >= 1000 => BreadcrumbLevel.error, // SEVERE, SHOUT
      >= 900 => BreadcrumbLevel.warning, // WARNING
      >= 800 => BreadcrumbLevel.info, // INFO
      _ => BreadcrumbLevel.debug, // CONFIG, FINE, FINER, FINEST
    },
    error: record.error,
    stackTrace: record.stackTrace,
  );
});
```

### 4. Track custom events

```dart
Pulse.track(
  'purchase_completed',
  properties: {
    'amount': 99.99,
    'currency': 'USD',
    'items': 3,
  },
);
```

### 5. Monitor network requests

With [`pulse_http`](https://pub.dev/packages/pulse_http):

```dart
import 'package:http/http.dart' as http;
import 'package:pulse_http/pulse_http.dart';

final client = Pulse.network != null
    ? PulseHttpClient(http.Client(), observer: Pulse.network!)
    : http.Client();
```

With [`pulse_dio`](https://pub.dev/packages/pulse_dio):

```dart
import 'package:dio/dio.dart';
import 'package:pulse_dio/pulse_dio.dart';

final dio = Dio();
if (Pulse.network != null) {
  dio.interceptors.add(PulseDioInterceptor(observer: Pulse.network!));
}
```

### 6. Track performance

```dart
final transaction = Pulse.startTransaction('dashboard_load');

try {
  final span = transaction.startSpan('fetch_user');
  final user = await api.fetchUser();
  span.finish();

  transaction.finish(status: 'ok');
} catch (e, st) {
  transaction.finish(status: 'error', error: e);
  Pulse.captureException(e, stackTrace: st);
  rethrow;
}
```

Errors are grouped by type and the first stack frame from your code; the key is
sent as the event's `fingerprint`. Pass your own to group differently, for
example every failure of one call together:

```dart
Pulse.captureException(e, stackTrace: st, fingerprint: 'dashboard-load');
```

### 7. Navigation, lifecycle, tags and user

Add `PulseNavigatorObserver` to record each push/pop/replace/remove as a
`navigation` breadcrumb and attach the current screen to every event —
errors included — as `context.route`:

```dart
MaterialApp(
  navigatorObservers: [PulseNavigatorObserver()],
  // go_router: GoRouter(observers: [PulseNavigatorObserver()])
)
```

Route names come from `RouteSettings.name` (unnamed routes fall back to their
runtime type); pass `routeNameExtractor` to customize. Route arguments are never
recorded. Dialogs and sheets get breadcrumbs but don't change the current route.
For navigation the observer can't see (tabs, page views), call
`Pulse.setCurrentRoute('settings/profile')`.

App lifecycle changes (`resumed`, `inactive`, `hidden`, `paused`, `detached`) are
recorded as `app.lifecycle` breadcrumbs automatically — call
`WidgetsFlutterBinding.ensureInitialized()` before `Pulse.initialize`, or turn it
off with `captureAppLifecycle: false`.

Tags and the user are attached to every subsequent event's context:

```dart
Pulse.setTag('flavor', 'staging');
Pulse.setUser(const PulseUser(id: 'u_42', data: {'plan': 'pro'}));

// On sign-out:
Pulse.setUser(null);
Pulse.removeTag('flavor');
```

Pulse never sets a user on its own; prefer an opaque `id` over personal data. Tag
keys and `PulseUser.data` keys matching sensitive patterns are redacted by the
sanitizer.

### 8. Pulse Debug Inspector (development only)

Wrap your `MaterialApp` with `PulseInspector.builder()` to get a floating
in-app overlay to inspect all captured telemetry without leaving your app:

```dart
MaterialApp(
  // Automatically disabled in release builds (kReleaseMode guard)
  builder: PulseInspector.builder(enabled: true),
  home: const MyHomePage(),
)
```

Tap the floating `💚` button to open the inspector. Browse errors, breadcrumbs,
network requests, performance transactions, and SDK status — all offline.

The **Errors** tab groups repeats of the same error into one row with a `×N`
count. Errors are the same when they have the same `fingerprint`: by default
the same type and the same first stack frame from your code. Each row shows
the culprit widget, its location and the route. Tapping a row opens the newest
occurrence. The fingerprint is sent with the event, so a backend can group the
same way.

The **Network** tab has a filter bar. Terms are combined with AND:

| Term | Matches |
|------|---------|
| `users` | method, URL or status contains the text |
| `status:4xx` / `status:404` / `status:>=400` / `status:error` | status class, exact code, comparison, or failed requests |
| `method:post` | HTTP method |
| `host:api` | host contains the text |
| `ms:>500` | duration in milliseconds (`>`, `>=`, `<`, `<=`) |
| `-term` | excludes matches of any term |

Event details open as a collapsible JSON tree (toggle to raw JSON). Network
details also offer **Copy as cURL**. The command is built only from what Pulse
captured after sanitization, so it has headers or a body only if
`captureHeaders` / `captureBody` are on, and sensitive headers and body fields
appear as `[REDACTED]`.

### 9. Observe events in your own tooling

Implement `PulseEventObserver` to see every event after sanitization, for
example to feed a custom debug panel or log. No `pulse_dev` import is needed.

```dart
final class ConsoleObserver implements PulseEventObserver {
  @override
  void onEvent(PulseEvent event) => debugPrint('pulse: ${event.type.name}');
}

final observer = ConsoleObserver();
Pulse.addEventObserver(observer);
// ...
Pulse.removeEventObserver(observer);
```

Observers are called synchronously on the pipeline; keep `onEvent` cheap.
An exception thrown by an observer is caught and logged, never rethrown.

### 10. Keep unsent events across restarts

Events wait in an in-memory queue until the transport accepts them, so a
crash or an app kill while offline loses them. To keep them on disk, pass a
`FilePulseStorage`. Pulse doesn't pick the directory or add a plugin, so get
one from [`path_provider`](https://pub.dev/packages/path_provider):

```dart
import 'package:path_provider/path_provider.dart';

final dir = await getApplicationSupportDirectory();
await Pulse.initialize(
  PulseConfig(
    dsn: '...',
    transport: MyTransport(),
    storage: FilePulseStorage(directory: '${dir.path}/pulse'),
  ),
);
```

Events left from the previous run are sent when Pulse starts. Only sanitized
events are written, the file is capped at 1 MiB by default (`maxBytes`), and on
the web events stay in memory.

---

## Configuration Reference

```dart
PulseConfig(
  dsn: 'https://key@ingest.example.com/1',       // required
  environment: 'staging',                         // default: 'production'
  release: '2.0.0+42',                            // app version
  debug: true,                                    // verbose SDK logging
  enabled: true,                                  // global kill-switch
  sampleRate: 0.25,                               // event sampling 0.0–1.0
  maxBreadcrumbs: 100,                            // default breadcrumb capacity
  captureFlutterErrors: true,                     // hook FlutterError.onError
  captureUnhandledErrors: true,                   // hook runZonedGuarded
  captureAppLifecycle: true,                      // lifecycle breadcrumbs
  silentFlutterErrors: PulseSilentErrorHandling.breadcrumb, // or capture / ignore
  minLogLevel: BreadcrumbLevel.info,              // lowest Pulse.log level kept
  captureDebugPrint: false,                       // record debugPrint lines
  transport: MyCustomTransport(),                 // custom delivery backend
  storage: FilePulseStorage(directory: dirPath),  // keep unsent events on disk
  maxQueueSize: 100,                              // most events kept queued
  sanitizer: MyCustomSanitizer(),                 // custom privacy rules
  logger: MyDebugLogger(),                        // custom SDK logging
  processors: [MyEnrichmentProcessor()],          // event enrichment chain
  network: PulseNetworkConfig(
    enabled: true,
    captureHeaders: false,
    captureBody: false,
    sampleRate: 1.0,
    redactQueryParameters: const {'token', 'key'},
  ),
  performance: PulsePerformanceConfig(
    enabled: true,
    sampleRate: 0.1,
    detectSlowOperations: true,
    slowOperationThreshold: Duration(seconds: 2),
  ),
  sanitization: PulseSanitizationConfig(
    additionalRedactedKeys: const {'employee_id', 'org_secret'},
  ),
)
```

**Slow frames.** With `detectSlowOperations`, a frame is slow when its build
or raster time exceeds `slowOperationThreshold` (default 16 ms). Slow frames are
recorded as `ui.performance` breadcrumbs, at most one per second. A burst of jank
becomes a single `Slow frames detected (N)` breadcrumb carrying the frame count
and the worst build and raster times, so it doesn't push other breadcrumbs out
of the trail.

---

## Safe Failure Guarantee

The Pulse SDK **never crashes your application**. Every integration is isolated:

- SDK internal errors are swallowed and optionally logged via `PulseLogger`
- `Pulse.initialize` never throws: an integration that can't be installed
  (for example because `WidgetsFlutterBinding.ensureInitialized()` wasn't
  called first) is logged and left out
- `FlutterError.onError` is chained — the handler that was there before Pulse
  is called first, and Pulse still captures the error if it throws. `Pulse.close()`
  restores it only if no other handler replaced Pulse's in the meantime
- `Pulse.run` passes every error on to the surrounding zone after capturing
  it, so it is still printed and reaches other handlers as it would without
  Pulse. Errors go to the client that is current when they happen
- Network capture never fails your request: if recording a request goes
  wrong, the request carries on untouched
- The `PulseInspector` is a pure no-op in release mode, and keeps your app's
  text direction

---

## Related Packages

| Package | Description |
|---------|-------------|
| [`pulse_dev`](https://pub.dev/packages/pulse_dev) | Pure Dart core — events, pipeline, interfaces |
| [`pulse_http`](https://pub.dev/packages/pulse_http) | `package:http` network adapter |
| [`pulse_dio`](https://pub.dev/packages/pulse_dio) | `package:dio` network interceptor |

---

## Contributing

See [CONTRIBUTING.md](https://github.com/alamin-karno/pulse/blob/main/CONTRIBUTING.md).

## License

MIT — see [LICENSE](LICENSE).
