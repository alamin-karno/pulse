# Changelog

All notable changes to the Pulse SDK monorepo are documented here.
Each package maintains its own detailed changelog:

- [`pulse_dev` CHANGELOG](packages/pulse_dev/CHANGELOG.md)
- [`pulse_dev_flutter` CHANGELOG](packages/pulse_dev_flutter/CHANGELOG.md)
- [`pulse_dio` CHANGELOG](packages/pulse_dio/CHANGELOG.md)
- [`pulse_http` CHANGELOG](packages/pulse_http/CHANGELOG.md)

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## 0.3.0

Reading events back, persistent offline storage, ready-made transports, error
fingerprints, and robustness fixes from the 1.0 readiness review. Released as
`pulse_dev` 0.3.0, `pulse_dev_flutter` 0.3.0, `pulse_http` 0.3.0 and
`pulse_dio` 0.3.0; the three dependent packages now require `pulse_dev`
`^0.3.0`. No breaking API changes. See each package's own CHANGELOG for
details.

Behaviour to note when upgrading:
- Errors caught by `Pulse.run` are now passed on to the surrounding zone after
  being captured, so they are printed and reach other handlers, as they would
  without Pulse. Before, Pulse swallowed them.
- Error and exception events carry a `fingerprint` field in their JSON.
- When the offline queue is full, breadcrumbs are dropped before other
  events instead of strictly the oldest event.
- `PulseNetworkConfig.redactQueryParameters` now matches keys
  case-insensitively and uses `PulseSanitizationConfig.redactedValue`.
- The inspector's error grouping falls back to the message's first line only.

### Added

- **pulse_dev**: `PulseEvent.fromJson` / `tryFromJson`, plus `fromJson` on every
  event type, `PulseContext`, `PulseUser`, `PulseErrorDetails` and `PulseSpan`,
  so serialized events can be read back (groundwork for persistent offline
  storage).
- **pulse_dev**: `FilePulseStorage` keeps unsent events in a file so they survive
  an app restart or crash, and events left from the last run are sent when Pulse
  starts. It's opt-in and adds no dependency; the app supplies the directory.
  **pulse_dev_flutter**: re-exports `FilePulseStorage` and `InMemoryPulseStorage`.
- Ready-made transports. **pulse_dev**: `ConsoleTransport` prints each event for
  development. **pulse_http**: `PulseHttpTransport` POSTs each event as JSON to an
  endpoint you choose, with retry decided by the response status.
  **pulse_dev_flutter**: re-exports `ConsoleTransport`.
- Error grouping travels with the event. **pulse_dev**: `ErrorEvent` and
  `ExceptionEvent` have a `fingerprint`, which the pipeline fills in after
  sanitization, and `PulseFingerprint` computes the default (type plus the
  first stack frame from app code). **pulse_dev_flutter**:
  `Pulse.captureException` and `Pulse.captureError` take a `fingerprint` to
  group differently, and the inspector groups by the event's fingerprint.

### Fixed

Robustness fixes from the 1.0 readiness review (`docs/1.0-readiness.md`,
section A).

- **pulse_dev_flutter**: `Pulse.initialize` no longer throws into the app (an
  integration that can't be installed is logged and skipped); `Pulse.run`
  uses the current client and passes errors on to the surrounding zone
  instead of swallowing them; `Pulse.close()` no longer removes a
  `FlutterError.onError` handler installed after Pulse; the inspector keeps
  right-to-left apps right-to-left.
- **pulse_dev**: a throwing processor no longer undoes earlier processors;
  the queue sends events stored during a flush, retries by itself when a
  backoff ends, never sends an event twice on close, and drops breadcrumbs
  before errors when full; network capture never throws; transaction and span
  names are sanitized; query-parameter redaction matches keys
  case-insensitively.
- **pulse_dio**: start times survive interceptors that copy the request
  options, and bodies that aren't JSON (such as `FormData`) are recorded as a
  placeholder instead of getting the event dropped.
- Docs: 23 dartdoc warnings fixed, and docs and READMEs that described
  behaviour the code doesn't have were corrected.

## 0.2.0

Navigation, lifecycle, scope, logging and richer Flutter error detail, plus
privacy fixes for network events. Released as `pulse_dev` 0.2.0,
`pulse_dev_flutter` 0.2.0, `pulse_http` 0.2.0 and `pulse_dio` 0.2.0; the three
dependent packages now require `pulse_dev` `^0.2.0`. See each package's own
CHANGELOG for details.

Behaviour to note when upgrading:
- Silent Flutter errors (`FlutterErrorDetails.silent`) are now recorded as
  `flutter.error` warning breadcrumbs instead of error events
  (`PulseConfig.silentFlutterErrors` restores full capture).
- `stringRedactionPatterns` now also apply to breadcrumb messages and to
  Flutter error `details` text.
- With `captureHeaders` / `captureBody` on, sensitive headers and body fields
  are redacted.

### Added

- **pulse_dev_flutter**: `PulseNavigatorObserver` (navigation breadcrumbs, and
  the current route on every event), app lifecycle breadcrumbs, `Pulse.setTag` /
  `Pulse.setUser`, and a better Debug Inspector: Network filter bar, JSON tree
  view and Copy as cURL.
- **pulse_dev**: `PulseUser`, plus tags, user and route on `PulseContext`.
- **pulse_dev_flutter**: Flutter errors carry `details` (library, context, culprit
  widget and its project-relative location); silent Flutter errors become
  warning breadcrumbs by default; the inspector groups repeated errors as `×N`.
  **pulse_dev**: `PulseErrorDetails` on `ErrorEvent` / `ExceptionEvent` and
  `PulseConfig.silentFlutterErrors`.
- **pulse_dev_flutter**: `Pulse.log` (lazy, level-filtered log breadcrumbs) and
  opt-in `debugPrint` capture; **pulse_dev**: `PulseConfig.minLogLevel` and
  `captureDebugPrint`, and breadcrumb messages now go through
  `stringRedactionPatterns`.

### Fixed

- **pulse_dev_flutter**: network events and Flutter framework errors now reach the
  Debug Inspector, and Flutter errors carry breadcrumbs again.
- **pulse_dev**: breadcrumbs attached to errors and exceptions are now sanitized.
- **pulse_dev_flutter**: slow-frame detection judges frames by build/raster time
  instead of total span, and reports at most one aggregated breadcrumb per
  second, so jank no longer pushes other breadcrumbs out of the trail.
- **pulse_dev_flutter**: `PulseEventObserver` is now re-exported, so
  `Pulse.addEventObserver` no longer needs a direct `pulse_dev` import.
- **pulse_dev**: network event headers and bodies are now sanitized, so
  `Authorization`, cookies and sensitive body fields no longer reach the
  transport, the Debug Inspector or Copy as cURL when `captureHeaders` /
  `captureBody` are on.

### Tooling

- `dev` is now the repository's default branch; `CONTRIBUTING.md` documents it.

---

## 0.1.1

Post-release pub.dev score and code-quality pass across all 4 packages (no public API
changes). Released as `pulse_dev` 0.1.1, `pulse_dev_flutter` 0.1.1, `pulse_http` 0.1.1
and `pulse_dio` 0.1.1. See each package's own CHANGELOG for details.

### CI

- Adopted git flow: feature/bugfix PRs target `dev`; `release/x.y.z` and `hotfix/*`
  PRs target `main`. A new `Branch Policy` workflow enforces the source → target rules
  and rejects release PRs that still have an `Unreleased` changelog section.
- `CI` now runs on PRs into `dev`/`main` and on pushes to `dev`/`main` only — previously
  every job ran twice per PR (branch push + pull_request).
- `Publish to pub.dev` now publishes one package per `<package>-v<version>` tag, verifies
  the tag is on `main` and matches the pubspec version and changelog, and configures
  pub.dev OIDC credentials (previously missing, so tag-triggered publishing would have
  failed).
- `Validate Packages` is now a weekly/manual drift check covering all 4 packages
  (PR dry-runs are already covered by `CI`).
- Fixed the scheduled `Validate Packages` dry-run failing with "1 checked-in file is
  modified in git". Flutter 3.47+ auto-migrates `analysis_options.yaml` during
  `flutter pub get` (adds `analyzer.exclude` for `build/**` and platform dirs). The
  migrated excludes are now committed for `pulse_dev_flutter` and `pulse_example`,
  and every workflow that publishes or dry-runs now restores tooling-modified tracked
  files first, with a `::warning::` annotation showing the diff.

### Tooling

- `melos run check` now invokes its sub-scripts via `dart run melos`, so it works with
  the workspace's pinned melos (e.g. `fvm exec dart run melos run check`) and no longer
  requires a globally activated `melos`.
- Fixed stale `pulse-dart/pulse` links in `CONTRIBUTING.md` and `SECURITY.md`; feature
  requests now go to GitHub Issues (Discussions aren't enabled).
- Pinned Flutter 3.47.6 via FVM (`.fvmrc`); every CI workflow now reads the version
  from `.fvmrc` instead of floating on the latest stable channel. `CONTRIBUTING.md`
  documents running melos via `fvm exec dart run melos …`.
- Migrated the Melos config from `melos.yaml` to the `melos:` key of the root
  `pubspec.yaml` (required since Melos 7; the package list now comes from pub's
  `workspace:`), converted scripts to Melos 8's `exec.command` syntax, and added
  `melos` as a root dev dependency. `melos run …` works again.

- Added a per-package `example/` so pub.dev scores each package's own usage example.
- Shortened `pulse_dev`, `pulse_dev_flutter`, and `pulse_http` pubspec descriptions to
  fit pub.dev's 60–180 character guidance.
- Completed dartdoc coverage on the remaining undocumented public API members.
- Removed a leftover `dart create` template stub (`lib/src/pulse_http_base.dart`,
  `lib/src/pulse_dio_base.dart`) that shipped unused in `pulse_http`/`pulse_dio`.
- Fixed a Flutter Web incompatibility in `pulse_dev_flutter` caused by a `dart:io`
  import in `FlutterContextCollector`.
- Added `.github/ISSUE_TEMPLATE/`, a PR template, and `.github/FUNDING.yml`.

---

## 0.1.0

### Highlights

Initial release of the full Pulse SDK suite — 4 packages covering 8 phases of development:

| Package             | Version | Description                                                                          |
|---------------------|---------|--------------------------------------------------------------------------------------|
| `pulse_dev`         | 0.1.0   | Pure Dart core — events, pipeline, sanitization, network, performance, offline queue |
| `pulse_dev_flutter` | 0.1.0   | Flutter integration — error capture, context, debug inspector                        |
| `pulse_dio`         | 0.1.0   | Dio interceptor for network monitoring                                               |
| `pulse_http`        | 0.1.0   | `package:http` wrapper for network monitoring                                        |

### pulse_dev

- Event system with 6 typed event types (`ErrorEvent`, `ExceptionEvent`, `BreadcrumbEvent`, `CustomEvent`, `NetworkEvent`, `TransactionEvent`)
- Composable `EventPipeline` with processors → sanitizer → transport
- `DefaultSanitizer` with recursive redaction of 20+ sensitive key patterns
- `PulseNetworkObserver` for framework-agnostic network monitoring
- `PulseTransaction` and `PulseSpan` for performance instrumentation
- `EventQueue` with FIFO ordering, exponential backoff, and event expiration
- `PulseEventObserver` for telemetry subscription

### pulse_dev_flutter

- `Pulse` static facade — `initialize`, `captureException`, `captureError`, `addBreadcrumb`, `track`, `startTransaction`, `run`
- `FlutterErrorIntegration` — hooks `FlutterError.onError` without breaking existing handlers
- `ZoneErrorIntegration` — captures unhandled async errors via `runZonedGuarded`
- `FlutterPerformanceIntegration` — startup time and slow frame detection
- `FlutterContextCollector` — platform device context collection
- `PulseInspector` — in-app debug overlay (development-only, zero cost in release)

### pulse_dio

- `PulseDioInterceptor` — automatic Dio HTTP monitoring with configurable redaction

### pulse_http

- `PulseHttpClient` — drop-in `BaseClient` wrapper for `package:http` monitoring

### Infrastructure

- Dart Pub Workspace monorepo with Melos scripting
- GitHub Actions CI — format, analyze, test all packages on every push and PR
- `dart pub publish --dry-run` validation step in CI
- Full architecture documentation in `docs/architecture.md`
