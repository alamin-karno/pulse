# Feature audit: what Pulse can adopt from DevPul

Planning document. Not a commitment: each item still goes through the phase-gated
workflow in `CLAUDE.md` (propose, implement only that scope, run checks, update
changelogs/READMEs, report) before it is built.

- **Source compared:** [ictsolved/devpul](https://github.com/ictsolved/devpul) (MIT).
  Ideas only. Don't copy code or names; everything here is designed for Pulse.
- **Audit started:** 2026-12-03. Update the status column whenever an item moves.

## 1. The key difference that shapes every item

DevPul is a **debug-only** tool. It streams events to a browser tab and does nothing
in release builds. Pulse is an **SDK that runs in production apps** and sends events
through `PulseTransport`, so:

- Features that produce events (breadcrumbs, context, error detail) adopt
  directly. They run in release too, so they must be cheap, sanitized, and never throw.
- Features that change app behaviour (mocks, debug actions, overrides) must be
  **inert in release builds** (`kReleaseMode` guard, like `PulseInspector`), and
  must live outside `pulse_dev` if they need Flutter.
- Architecture rules still apply: `pulse_dev` stays Flutter-free, there is no
  `dart:io` on web paths, sanitization can't be bypassed, and nothing is coupled to the cloud.

## 2. Status at a glance

| # | Item | Tier | Status |
|---|---|---|---|
| 1 | `PulseNavigatorObserver`: route breadcrumbs, current route on events | 1 | ✅ Done: #9 (`feature/navigation-lifecycle-scope-inspector`) |
| 2 | App lifecycle breadcrumbs | 1 | ✅ Done (same branch) |
| 3 | `Pulse.setTag` / `setUser` scope | 1 | ✅ Done (same branch) |
| 4 | `Pulse.log` with a lazy message, `debugPrint` capture, `package:logging` bridge | 1 | ✅ Done: #13 (`feature/pulse-log`) |
| 5 | Richer Flutter error detail (widget, location, `silent`, local grouping) | 1 | ✅ Done: `feature/flutter-error-detail` |
| 6 | Inspector network tab: filter syntax, JSON tree, copy as cURL | 1 | ✅ Done (same branch) |
| 7 | Cause tracking (`PulseCause`) via zones | 2 | 📋 Planned |
| 8 | Debug actions in the inspector | 2 | 📋 Planned |
| 9 | Network mocking and simulated offline in `pulse_http` / `pulse_dio` | 2 | 📋 Planned |
| 10 | `pulse_test` package: record events per test, dump on failure | 2 | 📋 Planned |
| 11 | Session / bug-report export from the inspector | 2 | 📋 Planned |
| 12 | State-management observers (Bloc, Riverpod) | 2 | 📋 Planned |
| 13 | DevTools / `dart:developer` transport | 3 | 💤 Later |
| 14 | MCP server for coding agents | 3 | 💤 Later |
| 15 | Plugin registry, display overrides, SQLite and file browsers | 3 | ❌ Out of scope |

Items beyond DevPul are in §5, and bugs found during the audit are in §6.

## 3. Done: Tier 1 items 1, 2, 3, 6

Shipped together on `feature/navigation-lifecycle-scope-inspector` (PR into `dev`).

- **Navigation:** `PulseNavigatorObserver({routeNameExtractor})` records
  `push / pop / replace / remove` as `navigation` breadcrumbs, titled after the route
  acted on (`pop Cart`), with `action/from/to` in the data. Dialogs are flagged
  `popup: true` and don't change the current route. Route arguments are never recorded.
  `Pulse.setCurrentRoute()` covers tab switches and similar.
- **Lifecycle:** `AppLifecycleIntegration` (installed automatically) records
  `app.lifecycle` breadcrumbs and collapses repeated states. It can be turned off with
  `PulseConfig.captureAppLifecycle`. It needs `WidgetsFlutterBinding.ensureInitialized()` before
  `Pulse.initialize`; without it, it logs a warning and doesn't throw.
- **Scope:** `PulseContext` gained `tags`, `user` (`PulseUser`), `route`. Values are
  captured into each event when it's created. Tag keys and `user.data` are sanitized.
- **Inspector:** `NetworkFilter` query language, `JsonTreeView`, `buildCurlCommand`.
- **Fixed on the way:** network events now use the main pipeline (the Network tab was
  always empty); `PulseClient.create` no longer builds a throwaway client (Flutter errors had
  no breadcrumbs); breadcrumbs attached to errors are sanitized.
- **Verified** on the iOS simulator (iPhone 17, iOS 27.2) by driving the example app.
- **Release impact:** `pulse_dev` → 0.2.0, and `pulse_dev_flutter` must require `^0.2.0`.

## 4. Remaining DevPul items: proposals

Each proposal records the API shape, where the code lives, privacy concerns, release-mode
behaviour, tests, version impact and rough size (S ≤ 1 day, M ≤ 3 days, L ≥ 1 week).

### 4. `Pulse.log` and log capture (Tier 1, S–M)

- **Why:** today only `addBreadcrumb` and `track` exist. Developers already log, and
  Pulse should pick those logs up without new habits.
- **API:**
  - `Pulse.log(Object Function() message, {PulseLogLevel level = info, String? name, Object? error, StackTrace? stackTrace})`.
    The closure isn't called when Pulse isn't initialized or the level is below a
    threshold (`PulseConfig.minLogLevel`).
  - Opt-in `PulseConfig.captureDebugPrint` wraps `debugPrint` and records each line as
    a `log` breadcrumb, then calls the original. It's restored on `Pulse.close()`.
  - `package:logging` bridge: a docs recipe
    (`Logger.root.onRecord.listen((r) => Pulse.log(() => r.message, ...))`) rather than a
    dependency. Make it a tiny `pulse_logging` package only if asked for.
- **Decide:** whether a log is a breadcrumb (category `log`) or a new event type. Prefer a
  breadcrumb: no change to the event model, and it shows up in error trails for free.
- **Privacy:** messages go through the sanitizer like any breadcrumb. Cap the
  message length, because a `debugPrint` of a whole JSON body is common.
- **Tests:** the closure isn't evaluated below the threshold; `debugPrint` is restored on close;
  sanitization of messages; nothing breaks when called before init.
- **Version:** additive → minor.

### 5. Richer Flutter error detail (Tier 1, M)

- **Why:** a `FlutterError` today records only the exception and stack. The useful part
  (which widget, where) is in `FlutterErrorDetails` and is lost.
- **Add to `ErrorEvent` / `ExceptionEvent` (optional fields):** `library`, `context`
  description (e.g. "while building Foo"), the culprit widget's type and creation location
  (`file:line`, which needs `--track-widget-creation`, the default in debug), plus `silent`.
- **Behaviour:** respect `details.silent` (skip it, or record it as a low-severity breadcrumb,
  configurable). Leave the "first frame of user code" calculation out of the hot path.
- **Inspector grouping:** group identical errors on the device by a fingerprint
  (type + top user frame). The Errors tab shows `×N`. This grouping stays on the device;
  it is **not** the deferred server-side grouping.
- **Privacy:** widget descriptions can contain user text (e.g. `Text("john@…")`).
  Pass them through the sanitizer and truncate them.
- **Version:** new optional fields on events → minor; serialization tests required.

### 7. Cause tracking with `PulseCause` (Tier 2, M–L)

- **Idea:** `PulseCause('checkout').run(() async { ... })` stores a value in a Dart zone,
  and every network event, span and breadcrumb created inside it gets `cause: checkout`.
- **Benefit beyond DevPul:** it links network calls to the transaction that was running, which
  Pulse can't do today (`NetworkEvent` has no `transaction_id`).
- **Where:** a zone key in `pulse_dev` (pure Dart). `pulse_http` and `pulse_dio` read it when
  they build `NetworkEvent`s.
- **Risk:** zones don't propagate across isolates or some plugin callbacks; document
  that. Measure the overhead.
- **Version:** additive → minor in `pulse_dev`, `pulse_http`, `pulse_dio`.

### 8. Debug actions (Tier 2, M)

- **API:** `Pulse.action('Clear cache', () => cache.clear(), params: [PulseParam.bool('hard')])`.
  It shows up as a button, with simple typed inputs, in a new inspector "Actions" tab.
- **Release:** registration does nothing when `kReleaseMode` is true; nothing is kept and no UI is built.
- **Where:** `pulse_dev_flutter` only.
- **Safety:** an exception thrown by an action is caught and shown in the inspector; it never reaches the app.

### 9. Network mocking and simulated offline (Tier 2, L)

- **Idea:** rules (`url` pattern + method → respond / fail / delay) and an inspector
  "simulate offline" switch, enforced in `PulseHttpClient` and `PulseDioInterceptor`.
- **Benefit for Pulse itself:** a realistic way to exercise the offline queue.
- **Release:** must be impossible to enable in release builds (guard where the rules
  are applied, not only in the UI).
- **Events:** mocked responses are marked `mocked: true` on `NetworkEvent` so they're
  never mistaken for real traffic.
- **Version:** minor in `pulse_http`, `pulse_dio`; maybe a small interface in `pulse_dev`.

### 10. `pulse_test` package (Tier 2, M)

- **Idea:** a recording `PulseTransport` plus a test helper that keeps the events of each test
  and writes them to a JSON file when a test fails, so CI can keep it as an artifact.
- **Builds on:** `FakeClock` and `FakeIdGenerator`, which already exist.
- **New package:** follow the pub.dev-readiness checklist in the `pulse-sdk-development` skill
  (own `example/`, description length, topics, LICENSE, CHANGELOG).

### 11. Session / bug-report export (Tier 2, M)

- **Idea:** one inspector button that exports the current events, device context and
  (optionally) a screenshot as JSON, plus network as HAR, through the platform share sheet.
- **Privacy:** export only sanitized events, which are what the inspector already holds.
  Show a notice that the export may contain app data.
- **Dependencies:** the share sheet and screenshot need care. Prefer `RepaintBoundary` for the
  screenshot, and treat sharing as an optional integration so the core has no new dependencies.

### 12. State-management observers (Tier 2, S each)

- `PulseBlocObserver` (transitions and errors → breadcrumbs) and a Riverpod
  `ProviderObserver` (updates and failures → breadcrumbs).
- Ship them as **recipes in the docs** first. Make them separate packages
  (`pulse_bloc`, `pulse_riverpod`) only if there's demand, so the core packages
  don't depend on bloc or riverpod.
- **Privacy:** state objects can hold PII; record type names by default and make
  `toString()` opt-in.

### 13–15. Tier 3

- **13. DevTools transport:** a `PulseTransport` that posts through `dart:developer`
  `postEvent`, plus a DevTools extension. It fits the vendor-neutral rule; the extension UI is
  the big part.
- **14. MCP server:** lets coding agents read live events. It depends on item 13 (it needs a
  way to read events from outside the app). Revisit after 13.
- **15. Out of scope:** plugin registry, display overrides (text scale, locale, theme),
  SQLite and file browsers. These are app-debugging tools, not SDK features.

## 5. Improvements beyond DevPul (found during this work)

| Idea | Why | Size |
|---|---|---|
| Filter and search in the **Breadcrumbs** and **Errors** tabs, reusing the `NetworkFilter` approach (`category:navigation`, `level:warning`, text) | With 100 breadcrumbs, finding the navigation trail by scrolling is slow | S |
| Breadcrumb **category chips** (navigation / lifecycle / network / ui / log) | One-tap view of a single kind of breadcrumb | S |
| Show `context.route`, tags and user in the inspector **error list row** | The most useful context is visible without opening the error | S |
| Pretty-print **JSON request/response bodies** in the tree view (parse string bodies that are JSON) | Bodies are currently a single string | S |
| **Copy as cURL with redaction notice**: mark redacted headers in the output | Makes it obvious why a copied command fails | S |
| `Pulse.withScope((scope) { ... })` for temporary tags around one operation | Scope today is global only | M |
| Per-route **screen-time** spans from the navigator observer (opt-in) | Navigation data is already there; it gives "time on screen" for free | M |
| **Breadcrumb budget per category** (e.g. max 20 `ui.performance`) | Stops one noisy source from pushing out the rest (see §6) | S–M |

## 6. Bugs and gaps found during the audit

Fix these in their own `bugfix/*` branches before building more features on top.

1. ✅ **Fixed in #10.** **Slow-frame breadcrumbs flood the buffer.** *Found on the iOS simulator.*
   `flutter_performance_integration.dart` compares `FrameTiming.totalSpan` (which includes
   the wait for the screen refresh) with a fixed 16 ms `slowOperationThreshold`. On the
   simulator every frame takes about 18 ms, so about 100 "Slow frame detected" breadcrumbs
   appear in 15 s and push all navigation and lifecycle breadcrumbs out (`maxBreadcrumbs: 100`).
   **Fix:** judge frames by `buildDuration` / `rasterDuration` against the frame budget for the
   display's refresh rate; rate-limit or aggregate (one breadcrumb per burst with a count);
   consider a separate frame threshold instead of reusing `slowOperationThreshold`.
2. ✅ **Fixed in #11.** **Network headers and bodies are not sanitized.** `DefaultSanitizer.sanitizeHeaders`
   exists but nothing calls it. With `captureHeaders: true`, `Authorization` reaches the
   transport and the cURL output. *Already in `docs/ROADMAP.md`.*
3. ✅ **Fixed in #12.** **`PulseEventObserver` is not re-exported** from `pulse_dev_flutter`.
   *Already in `docs/ROADMAP.md`.*
4. **Testing caveat:** `Pulse.run` replaces `FlutterError.onError`, so inside
   `flutter_test` / `integration_test` the framework's own error report is swallowed and a
   failure prints "See exception logs above" with no log. Worth a note in the testing docs,
   or an option to chain to the previous handler's presentation.

## 7. Suggested order

1. `bugfix/*`: slow-frame flood (§6.1), then header sanitization (§6.2), then the export (§6.3).
2. Tier 1 item 4 (`Pulse.log`) and item 5 (error detail), as separate `feature/*` branches.
3. §5 quick wins: Breadcrumbs and Errors tab filters, route/tags in the error list row.
4. Tier 2 in this order: 7 (cause tracking), 10 (`pulse_test`), 9 (mocking), 8, 11, 12.
5. Tier 3 only on request.

## 8. Checklist for picking up any item

- [ ] Write a short proposal (scope, API, packages touched, version impact) and get approval.
- [ ] Branch from `dev`: `feature/<name>` or `bugfix/<name>`.
- [ ] Keep `pulse_dev` Flutter-free; no `dart:io` on web paths.
- [ ] Every new field that could hold PII goes through the sanitizer; add a test.
- [ ] Debug-only behaviour is guarded for release builds.
- [ ] `fvm exec dart run melos run format:check | analyze | analyze:flutter | test | test:flutter`.
- [ ] Update root and package `CHANGELOG.md` (`## Unreleased`) and READMEs; update this file's status table.
- [ ] Verify in the example app (iOS simulator walkthrough) for anything user-visible.
- [ ] PR into `dev`; no AI attribution anywhere.
