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
| 7     | Offline event queue                                          | Done; persistent storage (Unreleased)     |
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
- **Done (Unreleased)**: persistent (disk-backed) offline storage —
  `FilePulseStorage` in `pulse_dev`; see *Next* below.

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

## Next — 0.3.0 (proposed, client-side only)

Proposed order, not yet started. Each item is its own `feature/*` branch and PR
into `dev`, and scope is confirmed with the maintainer before work begins. Nothing
here touches cloud work (Phases 9+).

1. **Done (Unreleased)**: **Event deserialization** — prerequisite for item 2.
   `PulseEvent.fromJson` reads a stored event back into its subtype, and
   `PulseEvent.tryFromJson` returns `null` for corrupt or unknown records, so
   storage can skip them instead of throwing. Every event type, `PulseContext`,
   `PulseUser`, `PulseErrorDetails` and `PulseSpan` has a `fromJson`.
2. **Done (Unreleased)**: **Persistent offline storage** — the last open item
   from the 0.1 audit. `FilePulseStorage` in `pulse_dev` keeps queued events in a
   JSON Lines file, with no new dependency: the app passes the directory (for
   example from `path_provider`). It's opt-in, capped by `maxBytes`, keeps events
   in memory only on the web, and events left from a previous run are sent when
   Pulse starts.
3. **Done (Unreleased)**: **Ready-made transports** — `ConsoleTransport` in
   `pulse_dev` prints events for development, and `PulseHttpTransport` in
   `pulse_http` POSTs each event as JSON to a user-supplied endpoint (headers,
   timeout, custom body), with retry decided by the response status and left to
   the queue. Vendor-neutral: no Pulse endpoint or API key. Follow-ups, not
   started:
   - **Batching** — `PulseTransport.send` takes one event, so sending several
     per request needs an interface change (for example an optional
     `sendBatch`).
   - **Timed retry** — after a retryable failure the queue backs off, but
     nothing retries when the backoff ends; the next attempt waits for a new
     event or the next startup.
4. **Done (Unreleased)**: **Event fingerprint on the event** — `ErrorEvent` and
   `ExceptionEvent` carry a `fingerprint`, filled in by the pipeline after
   sanitization from `PulseFingerprint.compute` (the logic the inspector used).
   It can be set per event with `Pulse.captureException(fingerprint:)` /
   `Pulse.captureError(fingerprint:)` or from a processor, and the inspector
   groups by it. Not done: normalizing variable parts of messages (ids,
   numbers) in the message fallback — left to a backend or a processor.
5. **1.0 readiness review** — **Review done; robustness and doc fixes done
   (Unreleased); API decisions open.** Findings and
   the decisions needed are in [`1.0-readiness.md`](1.0-readiness.md). Proposed
   path: non-breaking robustness and doc fixes in 0.3.0, the breaking API cleanup
   in 0.4.0 as the release candidate, then 1.0.0 with no API changes.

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
