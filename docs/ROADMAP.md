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
| 7     | Offline event queue                                          | Done, **in-memory only** (see open items) |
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
- **Still open**: persistent (disk-backed) offline storage — the queue is in-memory
  only and does not survive an app restart. Planned for 0.3.0; see *Next* below.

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

1. **Event deserialization (`PulseEvent.fromJson`)** — prerequisite for item 2.
   `PulseStorage.retrieveAll()` returns `PulseEvent`s, but events can only be
   serialized today, so nothing written to disk can be read back. Add `fromJson`
   for every event type, `PulseContext` and `PulseErrorDetails`, with round-trip
   tests. Unknown or corrupt records must be skipped, never thrown.
2. **Persistent offline storage** — the last open item from the 0.1 audit. A
   disk-backed `PulseStorage` so queued events survive an app restart. It has to
   be web-safe (a file on IO platforms, a web-storage fallback or in-memory on
   web), keep `pulse_dev` Flutter-free, and cap size by count and bytes, dropping
   the oldest events first. Decide first: where it lives (`pulse_dev_flutter` or
   a new `pulse_storage` package) and which dependency, if any (`path_provider`,
   `shared_preferences`, or plain files).
3. **Ready-made transports** — today only `NoOpTransport` ships, so every user
   has to write a transport before events go anywhere. Candidates:
   - a console/log transport for development;
   - a generic HTTP transport that POSTs JSON to a user-supplied endpoint, with
     headers, batching and retry. It must be vendor-neutral: no Pulse endpoint or
     API key. It probably belongs in `pulse_http`, so `pulse_dev` stays
     dependency-free.
4. **Event fingerprint on the event** — the inspector already groups errors
   (`errorFingerprint` in `pulse_dev_flutter`). Moving the fingerprint into
   `pulse_dev` as a field on error and exception events lets any transport or
   backend group the same way. It could be overridable per event.
5. **1.0 readiness review** — audit the public API surface (what is exported and
   what should stay internal), confirm every public member has dartdoc, and decide
   what has to be stable before committing to 1.0 semver guarantees.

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
