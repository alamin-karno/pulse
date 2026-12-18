## Unreleased

### Added
- `PulseEvent.fromJson` reads a serialized event back into its subtype (by
  the `type` field), and `PulseEvent.tryFromJson` does the same but returns
  `null` for invalid input instead of throwing. Every event type, plus
  `PulseContext`, `PulseUser`, `PulseErrorDetails` and `PulseSpan`, has its
  own `fromJson`. A round trip keeps every field, except that durations keep
  whole milliseconds and stack traces come back as `StackTrace.fromString`.
  Invalid input throws a `FormatException` naming the field; an unknown
  breadcrumb level or error source (from a newer SDK) reads as `info` /
  `null`. This is groundwork for persistent offline storage.
- `FilePulseStorage`, a `PulseStorage` that keeps queued events in a JSON Lines
  file so they survive an app restart or crash. It adds no dependency: the app
  passes the `directory`. It is capped by `maxBytes` (default 1 MiB, oldest
  dropped first), skips lines it can't read back, never throws (it falls back
  to memory if the disk fails), and keeps events in memory only on the web
  (`FilePulseStorage.isSupported` is `false` there).
- `EventQueue.flushStored()` starts sending events already in storage.
- `ConsoleTransport`, a `PulseTransport` that prints a one-line summary of each
  event (and optionally the full JSON) for development. `output` redirects the
  lines (for example to `debugPrint`); it never throws and always reports
  success.
- `ErrorEvent.fingerprint` and `ExceptionEvent.fingerprint`: a key that groups
  events caused by the same problem, so a transport or backend can group the
  way the inspector does. It is serialized as `fingerprint` and left out when
  `null`. `copyWithFingerprint` changes it from an `EventProcessor`.
- `PulseFingerprint.compute` gives the default key, `type|where`, where
  `where` is the first stack frame from app code (without the column), the
  culprit widget's location, or the message's first line (up to 200
  characters). Frames from Dart, Flutter and Pulse packages are skipped and
  absolute `file:` paths are shortened. `PulseFingerprint.topAppFrame` returns
  just that frame.

### Changed
- `EventPipeline.fromConfig` now calls `EventQueue.flushStored()`, so events a
  persistent storage kept from a previous run are sent when Pulse starts instead
  of waiting for the next captured event. With the default in-memory storage
  nothing changes.
- `EventPipeline` fills in the default fingerprint of an error or exception
  that has none. It runs after the sanitizer, so the key is built from the
  sanitized event, and a fingerprint set earlier is kept.
- `DefaultSanitizer` runs `stringRedactionPatterns` over a fingerprint that
  was set before the pipeline.

### Fixed
- A processor that throws no longer undoes the processors before it: the
  event continues as it was just before the failing processor, so earlier
  redaction is kept.
- `EventQueue`: an event stored while a flush is running is sent when that
  flush ends, instead of waiting for the next event; after a retryable
  failure the queue retries by itself when the backoff ends; `close()` waits
  for a running flush, so no event is sent twice, and a transport that throws
  on `close()` no longer reaches the caller; when the queue is full,
  standalone breadcrumbs are dropped before other events.
- `PulseNetworkObserver.capture` never throws, so a failure while recording a
  request can't affect the app's request.
- `PulseNetworkConfig.redactQueryParameters` matches keys case-insensitively
  (`{'apiKey'}` now redacts `apikey` and `APIKEY`), and uses
  `PulseSanitizationConfig.redactedValue` instead of a fixed `[REDACTED]`.
- `DefaultSanitizer` runs `stringRedactionPatterns` over transaction and span
  names, which it skipped before.
- Docs: doc links to the Flutter `Pulse` class (23 dartdoc warnings) are now
  code spans; `PulseConfig.dsn` and `debug` say they are not read; the
  `DefaultSanitizer` docs show wrapping instead of subclassing a `final`
  class; `stringRedactionPatterns` lists what it covers; other references to
  things that don't exist were removed.

## 0.2.0

### Added
- `PulseUser`, plus `tags`, `user` and `route` on `PulseContext` (serialized
  as `context.tags`, `context.user` and `context.route` only when set), and
  `PulseContext.copyWithScope`.
- `PulseEvent.copyWithContext` on every event type, and `copyWithBreadcrumbs` on
  `ErrorEvent` / `ExceptionEvent`, so sanitizers can produce redacted copies.
- `PulseConfig.captureAppLifecycle` (default `true`), used by `pulse_dev_flutter`.
- `PulseNetworkObserver(contextProvider: ...)` lets each request pick up the
  current context.
- `PulseErrorDetails` and `PulseErrorSource`, and an optional `details` field
  on `ErrorEvent` and `ExceptionEvent`, serialized as `details` only when set.
  It holds the source (`flutter` / `zone`), library, context, culprit widget,
  its location, and whether the error was silent. Also `copyWithDetails` on
  both events.
- `PulseConfig.silentFlutterErrors` (`PulseSilentErrorHandling`, default
  `breadcrumb`), used by `pulse_dev_flutter`.
- `PulseConfig.minLogLevel` (default `BreadcrumbLevel.info`) and
  `PulseConfig.captureDebugPrint` (default `false`), used by `Pulse.log` and
  `debugPrint` capture in `pulse_dev_flutter`.
- `BreadcrumbEvent.copyWithSanitizedData` takes an optional
  `sanitizedMessage`.
- `NetworkEvent.copyWithSanitizedPayload`, used by sanitizers to produce a copy
  with redacted headers and bodies.

### Changed
- `DefaultSanitizer` now applies `PulseSanitizationConfig.stringRedactionPatterns`
  to `BreadcrumbEvent.message` (log lines are free text). Key-based redaction
  still applies only to `data`. With no patterns configured (the default),
  messages are unchanged.
- `DefaultSanitizer` also applies `stringRedactionPatterns` to
  `PulseErrorDetails.context` and `.widget`, which can contain app text.

### Fixed
- `DefaultSanitizer` now sanitizes the breadcrumbs attached to `ErrorEvent`s and
  `ExceptionEvent`s. Before, these breadcrumbs went to the transport unsanitized,
  because they were buffered before the pipeline ran. It also redacts sensitive
  tag keys and `PulseUser.data` in every event's context.
- `DefaultSanitizer` now sanitizes `NetworkEvent` headers and bodies. Before,
  with `PulseNetworkConfig.captureHeaders` / `captureBody` on, an
  `Authorization` header or a password in a request body reached the transport
  and event observers as-is, and `sanitizeHeaders` was never called. Now:
  - a header is redacted when its name is in
    `PulseSanitizationConfig.redactedHeaders` (now compared case-insensitively
    on both sides) or matches a sensitive key pattern (e.g. `X-Auth-Token`);
  - map and list bodies are sanitized recursively, including maps not typed
    `Map<String, dynamic>`;
  - JSON string bodies are decoded, sanitized and re-encoded (kept
    byte-for-byte when nothing is redacted);
  - form-encoded bodies have the values of sensitive keys redacted;
  - other text bodies go through `stringRedactionPatterns`.
  The URL is unchanged: query parameters are still redacted by
  `PulseNetworkObserver` using `redactQueryParameters`.

## 0.1.1

### Changed
- `kPulseSdkVersion` is now `0.1.1`, so events report the correct SDK version.
- Shortened the `pubspec.yaml` description to fit pub.dev's 60–180 character guidance.
- Added dartdoc to `PulseTransaction.create` (previously undocumented).
- Added `example/example.dart` demonstrating `PulseConfig`, `EventPipeline`, and a
  custom `PulseTransport` — needed for pub.dev's per-package example score.

## 0.1.0

Initial release of `pulse_dev` — the pure Dart core of the Pulse SDK.

### Added

#### Event System
- `PulseEvent` — sealed base class with unique ID, timestamp, and event type
- `ErrorEvent` — captures Dart `Error` instances with type, message, and stack trace
- `ExceptionEvent` — captures Dart `Exception` instances with type, message, and stack trace
- `BreadcrumbEvent` — structured breadcrumb with category, level, message, and metadata
- `CustomEvent` — arbitrary developer-defined events with typed properties
- `NetworkEvent` — HTTP request/response metric capture
- `TransactionEvent` — performance transaction with spans and duration measurement
- `PulseSpan` — lightweight child span within a transaction
- `PulseEventType` — enum for all event categories
- `BreadcrumbLevel` — severity levels for breadcrumbs (debug, info, warning, error)

#### Context
- `PulseContext` — immutable application/device metadata carrier (OS, locale, app version)

#### Configuration
- `PulseConfig` — immutable SDK configuration value object with DSN validation, sampling, and feature flags
- `PulseNetworkConfig` — network monitoring configuration (headers, body capture, URL redaction)
- `PulsePerformanceConfig` — performance monitoring configuration (sampling, slow operation detection)
- `PulseSanitizationConfig` — privacy sanitization configuration (additional redacted keys, string patterns)

#### Event Pipeline
- `EventPipeline` — orchestrates the full processing chain: processors → sanitizer → queue → transport
- `EventProcessor` — abstract interface for composable event enrichment and filtering
- `SanitizingProcessor` — convenience processor wrapping any `PulseSanitizer`
- `PulseEventObserver` — interface for telemetry event observation (used by the debug inspector)

#### Privacy & Sanitization
- `PulseSanitizer` — abstract interface for event sanitization
- `DefaultSanitizer` — production sanitizer with recursive redaction of 20+ sensitive key patterns including `password`, `token`, `authorization`, `api_key`, `cookie`, `secret`, `credit_card`, `ssn`, and more
- Recursive `Map` and `List` sanitization
- Configurable additional redacted keys via `PulseSanitizationConfig`
- String pattern sanitization via callbacks
- Maximum payload size protection

#### Network Monitoring
- `PulseNetworkObserver` — core network event capture abstraction
- Configurable URL parameter redaction
- Configurable header and body capture

#### Performance Monitoring
- `PulseTransaction` — abstract interface for performance transactions
- `ActivePulseSpan` — abstract interface for timing spans
- `RealPulseTransaction` — concrete transaction implementation with span tree support
- Configurable sampling rate

#### Transport
- `PulseTransport` — abstract interface for pluggable event delivery
- `PulseTransportResult` — delivery status enum (success, retryableFailure, permanentFailure)
- `NoOpTransport` — default no-operation transport for development and testing
- `InMemoryTransport` — in-memory transport for unit testing

#### Storage & Offline Queue
- `PulseStorage` — abstract storage interface for offline event persistence
- `InMemoryPulseStorage` — memory-backed storage implementation
- `EventQueue` — FIFO event queue with configurable retry, exponential backoff, max size, expiration, and duplicate protection

#### Breadcrumbs
- `BreadcrumbBuffer` — fixed-capacity circular ring buffer (configurable, default 100 entries)

#### Utilities
- `PulseLogger` — abstract interface for SDK-internal diagnostics
- `NoOpLogger` — default no-operation logger
- `Clock` — injectable clock interface for deterministic testing
- `SystemClock` — production wall-clock implementation
- `IdGenerator` — injectable ID generator interface
- `UuidGenerator` — UUID v4 implementation using `package:uuid`
- `kPulseSdkVersion` — SDK version constant
- `kPulseEventSchemaVersion` — event schema version constant
- `PulsePlatform` — string constants for standard platform identifiers
