## 0.3.0


### Added
- `PulseHttpTransport`, a `PulseTransport` that POSTs each event as JSON to an
  endpoint you choose, with optional `headers`, a per-request `timeout`
  (default 10 seconds) and an `encode` hook for a custom body shape. 2xx is
  success; 408, 429, 5xx, timeouts and network errors are retryable; any other
  status is a permanent failure. It never throws, and if its `client` is a
  `PulseHttpClient` it uses the plain client inside it, so its own requests
  are never captured.

### Changed
- Requires `pulse_dev` `^0.3.0`.

### Fixed
- Docs: the README no longer says `captureBody` records bodies;
  `PulseHttpClient` never records request or response bodies. Recording
  failures can no longer affect requests (via `pulse_dev`'s
  `PulseNetworkObserver.capture`, which now never throws).

## 0.2.0

### Changed
- Requires `pulse_dev` `^0.2.0`, so it can be used together with
  `pulse_dev_flutter` 0.2.0. No API changes in this package; with
  `captureHeaders` / `captureBody` on, headers and bodies are now redacted by
  `pulse_dev` 0.2.0's sanitizer.

### Documentation
- README: with `captureHeaders` / `captureBody` on, sensitive headers and body
  fields are now redacted by `pulse_dev`'s sanitizer (they were described as
  never captured, which was not accurate).

## 0.1.1

### Changed
- Shortened the `pubspec.yaml` description to fit pub.dev's 60–180 character guidance.
- Added `example/example.dart` — needed for pub.dev's per-package example score.

### Removed
- Deleted `lib/src/pulse_http_base.dart`, an unused leftover `dart create` template
  stub that was never exported.

## 0.1.0

Initial release of `pulse_http` — `package:http` wrapper for the Pulse SDK.

### Added

- `PulseHttpClient` — `BaseClient` wrapper for `package:http`
  - Captures HTTP method, URL, status code, duration, request/response sizes
  - Respects `PulseNetworkConfig` for header, body, and URL parameter redaction
  - Integrates with the Pulse event pipeline via `PulseNetworkObserver`
  - Drop-in replacement: wraps any existing `http.Client`
  - Safe failure mode: capture errors never affect the underlying HTTP request
  - Properly delegates `close()` to the underlying client
