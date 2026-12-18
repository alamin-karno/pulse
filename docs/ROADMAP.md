# Pulse Roadmap

## Phases 0–8 — implemented (first public release)

| Phase | Scope                                                        | Status                                    |
|-------|--------------------------------------------------------------|-------------------------------------------|
| 0     | Architecture & planning                                      | Done                                      |
| 1     | Monorepo foundation (packages, CI, licensing, docs skeleton) | Done                                      |
| 2     | Event system & pipeline                                      | Done                                      |
| 3     | Error intelligence (Flutter + zone error capture)            | Done                                      |
| 4     | Privacy & sanitization engine                                | Done                                      |
| 5     | Network intelligence (`pulse_http`, `pulse_dio`)             | Done                                      |
| 6     | Performance intelligence (transactions/spans)                | Done                                      |
| 7     | Offline event queue                                          | Done; persistent storage in 0.3.0         |
| 8     | Debug Inspector overlay                                      | Done                                      |

## Open items from the Phase 0–8 release (not cloud — fix these before/alongside a 1.0)

Found during a post-release audit. Fixed items are kept here (struck through) as a
record of what shipped in the pub.dev-readiness pass; only genuinely open items should
be pulled into GitHub issues.

- ~~`pulse_http`/`pulse_dio` ship a dead leftover template file~~ — **Fixed**: deleted
  `lib/src/pulse_http_base.dart` and `lib/src/pulse_dio_base.dart`.
- ~~`pulse_dev_flutter`'s `flutter_context_collector.dart` imports `dart:io Platform`,
  breaking Flutter Web~~ — **Fixed**: OS name now resolves via `defaultTargetPlatform`;
  OS version resolution moved behind a conditional import
  (`lib/src/context/os_version.dart`) so `dart:io` is never reachable on web.
- ~~No package has its own `example/` directory~~ — **Fixed**: each of the 4 packages
  now has `example/example.dart` (or `example/lib/main.dart` for
  `pulse_dev_flutter`), independent of the shared `examples/pulse_example` app.
- ~~`pubspec.yaml` `description:` exceeds pub.dev's 180-character guidance~~ —
  **Fixed** in `pulse_dev`, `pulse_dev_flutter`, and `pulse_http`.
- ~~`docs/architecture.md` was linked from the root README before it existed~~ —
  **Fixed**.
- ~~No `.github/ISSUE_TEMPLATE/`, PR template, or `.github/FUNDING.yml`~~ — **Fixed**.
- ~~A few public API members were undocumented~~ — **Fixed**: `PulseTransaction.create`,
  `PulseInspector`'s constructor, and `PulseDioInterceptor`'s constructor/overrides now
  have dartdoc.
- **Done (0.2.0)**: `DefaultSanitizer` now sanitizes `NetworkEvent` headers
  (`redactedHeaders` plus sensitive key patterns) and bodies (maps, lists, JSON
  and form-encoded strings), so with `captureHeaders` / `captureBody` on, secrets
  no longer reach the transport, observers or the inspector's Copy as cURL.
- **Done (0.2.0)**: `PulseEventObserver` is re-exported from
  `pulse_dev_flutter`, so `Pulse.addEventObserver` works without a direct
  `pulse_dev` import.
- **Done (0.3.0)**: persistent (disk-backed) offline storage —
  `FilePulseStorage` in `pulse_dev`.

## Shipped in 0.2.0

Released 2026-12-10 as `pulse_dev`, `pulse_dev_flutter`, `pulse_http` and `pulse_dio`
0.2.0. Full details are in `CHANGELOG.md`.

- Navigation breadcrumbs and the current route on events (`PulseNavigatorObserver`).
- App lifecycle breadcrumbs.
- `Pulse.setTag` and `Pulse.setUser`.
- `Pulse.log` and opt-in `debugPrint` capture.
- Richer Flutter error detail: library, context, the culprit widget and its location.
  Silent errors are configurable.
- Inspector: network filter, JSON tree view and Copy as cURL; repeated errors grouped.
- Privacy and quality fixes: network headers and bodies are sanitized, slow-frame
  breadcrumbs are throttled, and `PulseEventObserver` is re-exported.

## Shipped in 0.3.0

Released as `pulse_dev`, `pulse_dev_flutter`, `pulse_http` and `pulse_dio` 0.3.0.
No breaking API changes. Full details are in `CHANGELOG.md`.

- **Event deserialization**: `PulseEvent.fromJson` / `tryFromJson`, and `fromJson`
  on every event type, `PulseContext`, `PulseUser`, `PulseErrorDetails` and
  `PulseSpan`.
- **Persistent offline storage**: `FilePulseStorage` keeps queued events in a JSON
  Lines file in a directory the app supplies (no new dependency), capped by
  `maxBytes`, memory-only on the web; events left from a previous run are sent at
  startup.
- **Ready-made transports**: `ConsoleTransport` (`pulse_dev`) prints events for
  development; `PulseHttpTransport` (`pulse_http`) POSTs each event as JSON to a
  user-supplied endpoint, with retry decided by the response status. Vendor-neutral.
- **Event fingerprint**: `ErrorEvent` / `ExceptionEvent` carry a `fingerprint`,
  filled in after sanitization by `PulseFingerprint.compute`, overridable per event;
  the inspector groups by it.
- **1.0 readiness review** ([`1.0-readiness.md`](1.0-readiness.md)) and its
  non-breaking robustness and doc fixes (section A except A3, section D). The
  queue now also retries by itself when a backoff ends.

## Next — 0.4.0 (proposed, release candidate for 1.0)

Client-side only. Scope is confirmed with the maintainer before work begins.

1. **Settle the decisions** D1–D7 in [`1.0-readiness.md`](1.0-readiness.md):
   `PulseConfig.dsn`, unused config fields, how uncaught errors are caught
   (`PlatformDispatcher.onError` and `Pulse.run`), the policy for new event types,
   extension interfaces, `Pulse.network`, and sampling / queue eviction.
2. **A3**: make `captureUnhandledErrors` work, per the decision above.
3. **Breaking API cleanup** (sections B and C): stop exporting pipeline internals
   and test doubles, export the active span type, enums for span status and
   network error category, one error-category vocabulary across adapters, class
   modifiers, constructor defaults.
4. **Batching** — `PulseTransport.send` takes one event; sending several per
   request needs an interface change (for example an optional `sendBatch`), which
   belongs with decision D5.
5. Section E items as time allows (none are breaking).

Then **1.0.0**: 0.4.0 after a trial period, with no API changes.
Not planned: normalizing variable parts of messages (ids, numbers) in the
fingerprint's message fallback — left to a backend or a processor.

## Phases 9+ — deferred (cloud, dashboard, ecosystem)

**Not started. Do not begin without an explicit go-ahead from the maintainer**, even if
a request seems to imply it (e.g. "add analytics", "add a dashboard"). Ask first.

Deferred scope, roughly in the order it would make sense to build:

1. **Ingestion API** — a real HTTP transport implementation + backend to receive events
   (separate repo/service, not inside the SDK packages).
2. **Dashboard** — project overview, error grouping/fingerprinting, event timelines.
3. **App Health score** — aggregate crash-free rate, API success rate, latency,
   startup time into a single trend/score.
4. **Feature flags / remote config** — `Pulse.feature(...)`, rollout percentages,
   kill switches.
5. **Self-hosting story** — docker-compose or similar for the ingestion API + dashboard.
6. **Sponsorship program** — sponsor tiers, funding page, README/website recognition.
   `pubspec.yaml` `funding:` already points at a GitHub Sponsors URL; nothing beyond
   that has been built.

### Why deferred

The SDK itself (Phases 0–8) is the product's credibility — a Flutter/Dart developer
intelligence SDK with hundreds of thousands of pub.dev packages to compete against only
earns adoption if the client-side library is excellent, dependency-light, and trustworthy
on its own, with zero cloud lock-in. Building ingestion/dashboard/billing before the SDK
has real users risks months of infrastructure work validated by nobody. Revisit this
list once: the 4 published packages have real external adoption (issues, stars,
non-maintainer PRs), or a specific user/customer need forces the question.
