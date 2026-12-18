## 0.3.0


### Changed
- Requires `pulse_dev` `^0.3.0`.

### Fixed
- The request start time is kept in `RequestOptions.extra` instead of a map
  keyed by the options object. Events are no longer lost when a later
  interceptor passes on `options.copyWith(...)` (auth, retry), and entries no
  longer pile up when a later interceptor resolves or rejects the request.
- Bodies that aren't plain JSON (`FormData`, streams, `MultipartFile`) are
  recorded as a placeholder such as `<FormData>`, and raw bytes as
  `<N bytes>`. Before, the whole event was dropped because it couldn't be
  encoded.
- Request headers with several values are joined with `, ` instead of being
  printed as a list.
- Recording a request never affects it: failures while building the event
  are swallowed.
- Docs: the README says to add the interceptor first and how bodies are
  recorded.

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
- Added dartdoc to `PulseDioInterceptor`'s constructor and `onRequest`/`onResponse`/
  `onError` overrides (previously undocumented).
- Added `example/example.dart` — needed for pub.dev's per-package example score.

### Removed
- Deleted `lib/src/pulse_dio_base.dart`, an unused leftover `dart create` template
  stub that was never exported.

## 0.1.0

Initial release of `pulse_dio` — Dio interceptor for the Pulse SDK.

### Added

- `PulseDioInterceptor` — `Interceptor` implementation for `package:dio`
  - Captures HTTP method, URL, status code, duration, request/response sizes
  - Respects `PulseNetworkConfig` for header, body, and URL parameter redaction
  - Integrates with the Pulse event pipeline via `PulseNetworkObserver`
  - Safe failure mode: interceptor errors never affect the underlying Dio client
  - Supports all Dio request types (GET, POST, PUT, DELETE, PATCH, etc.)
