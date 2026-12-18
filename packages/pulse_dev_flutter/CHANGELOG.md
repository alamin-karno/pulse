## 0.3.0


### Added
- `ConsoleTransport` is re-exported, and the Quick Start shows it.
- `FilePulseStorage` and `InMemoryPulseStorage` are re-exported, so apps can
  keep unsent events on disk without a direct `pulse_dev` import. The README
  shows how to use it with `path_provider`.
- `Pulse.captureException` and `Pulse.captureError` take an optional
  `fingerprint` that replaces the default grouping key.

### Changed
- Requires `pulse_dev` `^0.3.0`.
- The inspector's Errors tab groups by the event's `fingerprint`. Default
  grouping is the same as before, except that a fallback to the message now
  uses only its first line (up to 200 characters), and frames from
  `pulse_http` and `pulse_dio` are skipped like other Pulse frames.

### Fixed
- `Pulse.initialize` never throws. Each integration is installed on its own;
  one that fails (for example the performance integration when
  `WidgetsFlutterBinding.ensureInitialized()` wasn't called first) is logged
  and skipped. Before, it threw after `FlutterError.onError` was already
  hooked, and a retry reported every Flutter error twice.
- `Pulse.run` sends each error to the client that is current when it happens
  (it used to keep the client from when `run` was called, so errors were lost
  if `run` came before `initialize`), and passes the error on to the
  surrounding zone instead of swallowing it.
- `Pulse.close()` restores the previous `FlutterError.onError` only if Pulse's
  handler is still installed, so it no longer removes a handler set after
  Pulse. The error is captured even when the previous handler throws.
- `Pulse.close()` always resets the SDK, even if closing the transport fails.
- `Pulse.startTransaction` falls back to a no-op transaction instead of
  throwing.
- The inspector no longer forces left-to-right text on the whole app.
- Docs: `Pulse.initialize` must come after `ensureInitialized()`, not before;
  the README's "Safe Failure Guarantee" now matches the behaviour.

## 0.2.0

Requires `pulse_dev` `^0.2.0`.

### Added
- `PulseNavigatorObserver`: records push/pop/replace/remove as `navigation`
  breadcrumbs and keeps track of the current screen. Every event then carries it as
  `context.route`. Route arguments are never recorded. An optional
  `routeNameExtractor` customizes the names.
- `Pulse.setCurrentRoute` / `Pulse.currentRoute` for navigation the observer can't
  see.
- App lifecycle breadcrumbs (`app.lifecycle`). These are on by default and controlled
  by `PulseConfig.captureAppLifecycle`.
- Flutter framework errors now carry `details`:
  - the reporting library;
  - what the framework was doing;
  - in debug builds, the culprit widget and its creation location, cut to the
    project-relative path so absolute paths never leave the device.

  Context and widget text are capped at 300 characters. Errors caught by
  `Pulse.run` carry `details.source: zone`.
- Silent Flutter errors (`FlutterErrorDetails.silent`) become `flutter.error`
  warning breadcrumbs by default instead of error events. Use
  `PulseConfig.silentFlutterErrors` to `capture` or `ignore` them.
- Debug Inspector: the Errors tab groups identical errors (same type and first
  app stack frame) into one row with an `×N` count, and shows the widget, its
  location and the route.
- `PulseErrorDetails`, `PulseErrorSource` and `PulseSilentErrorHandling` are
  re-exported.
- `Pulse.log(() => message, level:, name:, error:, stackTrace:)` records log
  lines as `log` breadcrumbs. The message closure is only evaluated when the
  SDK is initialized and the level passes `PulseConfig.minLogLevel`. Messages,
  error text and stack traces are each capped at 1000 characters; a throwing
  closure is swallowed.
- Opt-in `PulseConfig.captureDebugPrint` records every `debugPrint` line as a
  `log` breadcrumb (logger `debugPrint`). The original still runs and is
  restored on `Pulse.close()` / `Pulse.reset()`.
- `Pulse.setTag`, `Pulse.removeTag` and `Pulse.setUser` attach tags and a
  `PulseUser` (now re-exported) to every subsequent event.
- Debug Inspector: a filter bar in the Network tab (`status:4xx`, `method:post`,
  `host:api`, `ms:>500`, `-term`, free text), a collapsible JSON tree in event
  details (with a raw JSON toggle), and **Copy as cURL** for network events.

### Fixed
- `PulseEventObserver` is now re-exported, so `Pulse.addEventObserver` can be
  used without importing `pulse_dev` directly.
- Network events now go through the client's single pipeline. Before, adapters sent
  them through a separate pipeline that event observers never saw, so the Debug
  Inspector's Network tab stayed empty. That pipeline also had its own queue.
- `PulseClient.create` no longer builds the client twice. The Flutter error and
  performance integrations were attached to a throwaway client, so Flutter
  framework errors were captured without breadcrumbs and never reached the
  Debug Inspector.
- `Pulse.reset()` (test-only) now also uninstalls the Flutter error and lifecycle
  hooks.
- Slow-frame detection no longer floods the breadcrumb buffer. A frame is now
  slow only when its build or raster time exceeds
  `PulsePerformanceConfig.slowOperationThreshold`. Its total span, which
  includes waiting for vsync, is no longer used, because on a display or
  simulator refreshing slightly below 60 Hz it flagged every frame. Slow frames
  are reported as at most one `ui.performance` breadcrumb per second: the first
  one immediately, later ones combined into `Slow frames detected (N)`, whose
  data holds `frames`, the worst `build_ms` / `raster_ms` / `duration_ms`, and
  `budget_ms`. Previously ~100 breadcrumbs in 15 s pushed navigation, lifecycle
  and user breadcrumbs out of the trail.
- Debug Inspector: network details and **Copy as cURL** no longer show
  `Authorization`, cookies or other secrets when `captureHeaders` /
  `captureBody` are on; they show `[REDACTED]` (via the `pulse_dev` sanitizer
  fix).
- `PulseClient.close()` and `Pulse.reset()` now also remove the frame-timings
  hook, so a closed client stops recording slow frames.

## 0.1.1

### Fixed
- `FlutterContextCollector` no longer imports `dart:io`, which previously broke
  Flutter Web compatibility. OS name now resolves via `defaultTargetPlatform`; OS
  version resolution is isolated behind a conditional import
  (`lib/src/context/os_version.dart`) so `dart:io` is never reachable on web.

### Changed
- Shortened the `pubspec.yaml` description to fit pub.dev's 60–180 character guidance.
- Added dartdoc to `PulseInspector`'s default constructor (previously undocumented;
  the file-wide `public_member_api_docs` ignore was narrowed accordingly).
- Added `example/lib/main.dart` — a runnable Flutter app demonstrating initialization,
  exception capture, breadcrumbs, custom events, and the Debug Inspector overlay —
  needed for pub.dev's per-package example score.

## 0.1.0

Initial release of `pulse_dev_flutter` — the Flutter integration layer for the Pulse SDK.

### Added

#### Public API
- `Pulse` — static facade providing the complete developer-facing SDK API
  - `Pulse.initialize(config)` — initialize the SDK with configuration
  - `Pulse.run(callback)` — wraps app in error-capturing zone
  - `Pulse.captureException(exception, {stackTrace})` — manually capture exceptions
  - `Pulse.captureError(error, {stackTrace})` — manually capture errors
  - `Pulse.addBreadcrumb(message, {category, level, data})` — record breadcrumbs
  - `Pulse.track(name, {properties})` — track custom events
  - `Pulse.startTransaction(name, {operation})` — start a performance transaction
  - `Pulse.network` — expose `PulseNetworkObserver` for adapter packages
  - `Pulse.close()` — gracefully shut down the SDK
  - `Pulse.isInitialized` — boolean guard for safe SDK usage

#### Internal Architecture
- `PulseClient` — internal stateful coordinator managing all SDK subsystems

#### Flutter Error Integrations
- `FlutterErrorIntegration` — hooks `FlutterError.onError` and chains existing handlers
- `ZoneErrorIntegration` — captures unhandled errors via `runZonedGuarded`
- `FlutterPerformanceIntegration` — captures app startup time and slow frame detection
- `FlutterContextCollector` — collects `PulseContext` from Flutter platform APIs (device info, locale, OS)

#### Debug Inspector (development-only)
- `PulseInspector` — floating overlay widget for in-app telemetry inspection
  - `PulseInspector.builder()` — convenience builder for `MaterialApp.builder`
  - Zero overhead in release mode via `kReleaseMode` guard
- `InspectorState` — in-memory circular buffer for captured events (development only)
- Tab views for: Errors, Breadcrumbs, Network, Performance, System
- JSON inspection with clipboard copy
- Event detail view for all event types
- Clear local events action

#### Safe Failure Behavior
- All integrations are isolated — SDK failures never propagate into the host application
- Existing `FlutterError.onError` handlers are always preserved (chained, not replaced)
