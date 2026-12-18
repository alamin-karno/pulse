# Pulse Architecture

This document describes the current implemented architecture (Phases 0–8). For what's
deferred (cloud, dashboard, feature flags), see [ROADMAP.md](ROADMAP.md).

## Package dependency graph

```
pulse_dio  ──┐
             ├──> pulse_dev   (pure Dart: events, pipeline, interfaces)
pulse_http ──┘          ▲
                        │
pulse_dev_flutter ──────┘  (Flutter: public API, error capture, inspector UI)
```

`pulse_dev` has no dependency on Flutter, `http`, or `dio`. `pulse_http` and `pulse_dio`
depend only on `pulse_dev` plus their respective HTTP client package — neither depends on
Flutter, so both work in pure-Dart (CLI/server) contexts too.

## Event pipeline

Every event — error, exception, breadcrumb, custom, network, transaction — flows through
the same mandatory pipeline before it can leave the process:

```
Capture ──> EventProcessor(s) ──> SanitizingProcessor ──> Fingerprint ──> PulseTransport
```

- **Capture**: an integration point (`FlutterError.onError`, `runZonedGuarded`,
  `PulseHttpClient`, `PulseDioInterceptor`, or a manual `Pulse.captureException` /
  `Pulse.track` call) constructs a `PulseEvent` subclass.
- **EventProcessor**: user-supplied processors (`PulseConfig.processors`) may enrich or
  drop (`return null`) an event. Order is preserved.
- **SanitizingProcessor**: always runs last, unconditionally. Recursively redacts known
  sensitive keys (`password`, `token`, `authorization`, `api_key`, etc.) from event
  payloads, headers, and breadcrumb data. This stage cannot be disabled or bypassed —
  see [Privacy](#privacy) below.
- **Fingerprint**: an `ErrorEvent` or `ExceptionEvent` without a `fingerprint`
  gets the default from `PulseFingerprint.compute` — the type plus the first stack
  frame from app code, else the culprit widget's location, else the message's first
  line. It runs after the sanitizer so the key is built only from sanitized fields.
  A fingerprint set earlier (`Pulse.captureException(fingerprint:)` or a processor's
  `copyWithFingerprint`) is kept, and `DefaultSanitizer` runs its string patterns
  over it. The inspector's Errors tab groups by this field, and any transport or
  backend can do the same.
- **PulseTransport**: the only place bytes leave the SDK. `PulseConfig.transport`
  defaults to a no-op/local implementation; real transport is entirely the
  developer's choice (self-hosted, third-party, or Pulse Cloud once it exists).

Every `PulseEvent` is immutable, carries a unique id, a timestamp, an SDK/app/environment
context, and serializes deterministically via `toJson()`.

## Scope: tags, user and current route

`PulseContext` carries device/app metadata plus an application-set **scope**:
`tags` (`Pulse.setTag`), `user` (`Pulse.setUser`, a `PulseUser`) and `route` (the
current screen, from `PulseNavigatorObserver` or `Pulse.setCurrentRoute`).
`PulseClient` holds the mutable scope and stamps a snapshot of it into each event's
context when the event is captured. Network events get it through
`PulseNetworkObserver.contextProvider`. Every capture path, network included, goes
through the client's **one** `EventPipeline`, so event observers (the Debug
Inspector) and the transport see the same stream.

`DefaultSanitizer` redacts sensitive tag keys and `PulseUser.data` on every event,
and sanitizes the breadcrumbs attached to errors and exceptions as
`BreadcrumbEvent`s.

Navigation (`navigation`) and app lifecycle (`app.lifecycle`, controlled by
`PulseConfig.captureAppLifecycle`) are recorded as ordinary breadcrumbs.

## Offline queueing

`EventQueue` sits between the pipeline and the transport so that transport failures
(offline, backend down) don't drop events. Events are queued after the sanitizer, so
only redacted data is ever stored. Two `PulseStorage` implementations ship in
`pulse_dev`:

- `InMemoryPulseStorage` (the default) survives transient network failures within a
  process lifetime, but not an app restart or kill.
- `FilePulseStorage` keeps events in a JSON Lines file in a directory the app
  supplies, so they survive restarts and crashes. Events are read back with
  `PulseEvent.tryFromJson`; unreadable lines are skipped. The file is capped by
  `maxBytes` (oldest dropped first). File access sits behind a conditional import
  (`storage/file_backend.dart`), so `dart:io` is never reached on the web, where it
  keeps events in memory only.

`EventPipeline.fromConfig` calls `EventQueue.flushStored()` on startup, so events
left from a previous run are sent without waiting for a new event.

Delivery rules:

- One flush runs at a time. A flush asked for while one runs is queued behind
  it, so events stored mid-flush are not left waiting for the next capture.
- A `retryableFailure` stops the flush and starts an exponential backoff (1 s,
  doubling, capped at 60 s); a timer retries when it ends. `permanentFailure`
  drops the event.
- Over `PulseConfig.maxQueueSize`, standalone breadcrumbs are dropped before
  other events, oldest first.
- `close()` waits for a running flush, makes one last attempt (unless backing
  off), then closes the transport.

## Privacy

Sanitization is architecturally mandatory, not a configuration toggle:

- Default redaction covers common secret-shaped keys out of the box.
- `PulseSanitizationConfig.additionalRedactedKeys` lets consumers extend the list.
- A fully custom `PulseSanitizer` can be supplied, but every event — custom sanitizer or
  not — still passes through the pipeline's sanitizing stage before transport.
- The SDK never collects PII by default (no device identifiers, no user-entered values)
  unless the developer explicitly puts them into a breadcrumb/custom event payload.

## Network intelligence

`PulseNetworkObserver` (in `pulse_dev`) is transport-agnostic; `pulse_http` and
`pulse_dio` are thin adapters that call `observer.capture(...)` with method, URL,
duration, status, sizes, and error category. Headers/bodies are only captured when the
adapter explicitly passes them, and are still subject to sanitization + the
`PulseNetworkConfig` redaction options (`captureHeaders`, `captureBody`,
`redactQueryParameters`).

## Performance

`PulseTransaction` / spans are a manual instrumentation API (`Pulse.startTransaction`),
sampled via `PulsePerformanceConfig.sampleRate`. There is no automatic screen-render or
cold-start timing yet (open item, see ROADMAP.md).

## Debug Inspector

`pulse_dev_flutter`'s `PulseInspector` is a development-time overlay (wrapped via
`MaterialApp.builder`) that reads events already flowing through the local pipeline —
it does not talk to any backend, works fully offline, and is meant to disable itself
outside debug/profile builds when `enabled` is not explicitly forced.

## Failure isolation

The SDK is designed so an internal Pulse failure (a bad processor, a throwing
transport) is caught and logged through `PulseLogger`/`NoOpLogger`, never rethrown into
the host app's code path.
