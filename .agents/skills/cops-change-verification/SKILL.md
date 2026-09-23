# cops-change-verification — Software-Wide Change Verification for COPS

Invoke this skill at session start and before declaring ANY COPS change
complete. Module-only verification is insufficient: a change is complete
only when there is evidence it is correctly wired into the whole COPS
application and does not break software outside the edited module.

The canonical full text lives in `rule.md` → "Software-Wide Change
Verification Rule". This skill is the operational checklist.

## Core pipeline (mandatory)

```
CHANGE → TRACE ALL CONSUMERS → VERIFY WIRING → VERIFY INTEGRATION
       → VERIFY UI (if user-visible) → SOFTWARE-WIDE REGRESSION
       → PROVIDE EVIDENCE → ONLY THEN COMPLETE
```

No evidence → NOT VERIFIED. Module test only → NOT COMPLETE.

## 1. Software-wide impact analysis (before editing)

Repo-wide search for the touched contract: function name, API route,
event/input ID, output ID, database field, config key, state name, job
type, capability, CSS class, JS event, source/import registration,
documentation, tests.

Enumerate: producers, consumers, UI consumers, API consumers, DB
consumers, background jobs, caches/read models, reports, exports,
compatibility paths. Never assume a function is isolated because it
lives in one file.

## 2. Source/load wiring proof

For every new file or moved function prove it is loaded:
`R/app_sources.R`, `app.R`, `source(...)`, package/module imports,
JS/CSS includes, worker bootstrap, CLI bootstrap, API router
registration. A file on disk is NOT evidence COPS uses it. Required:
file is sourced, dependency order is correct, a runtime consumer
resolves the function.

## 3. Backend → API → UI wiring

Trace the whole path and verify every link:

```
UI control → browser event → Shiny input/JS request → server
observer/API route → service/helper → DB/file/runtime action →
response → UI refresh → rendered final state
```

"Backend function works" or "button exists" is not a stopping point.

## 4. UI controls — prove wired

Element exists in rendered DOM; expected ID; event listener registered;
Shiny input reaches server; observer fires; authorization gate correct;
backend operation executes; success/error response returns; UI updates;
state survives refresh/reload. For JS controls: no stale selector, no
duplicate handler, no recursive event loop, no uncaught Promise, no
console error.

## 5. UI change = real browser evidence

Static source inspection is insufficient for user-visible behavior. Use
the isolated COPS browser fixture / Playwright verification. Exercise
the actual click path: open page → locate control → click/change →
observe request/input → observe backend effect → observe rendered
result. Screens existing in source do not count as wired.

## 6. Backend-only change still requires UI-consumer audit

Search every UI/API consumer of the changed contract (field name, state
value, profile representation, job state, inventory representation):
table renderers, filters, badges, drawers, reports, exports, API
responses, JS, browser tests. If genuinely no UI impact — prove it by
repo-wide search and state it explicitly.

## 7. Shared contract change = test ALL consumers

Shared contracts include: asset/profile fields, racks.csv, jobs
schema/state, Agent heartbeat, inventory_rows, permissions, API response
envelopes, cache generation, notification state, rack/node telemetry,
route/session contracts. Testing only the owning module is prohibited:
enumerate affected consumers, update them, test them.

## 8. Database/file change verification

Verify writer, reader, migration, existing-data compatibility, cache/
read-model refresh, reload behavior, export behavior, API behavior, UI
rendering. A successful INSERT/UPDATE is not enough — test
write → close/reopen → read → render/use.

## 9. Save/persistence = round-trip test

change → save → reload process/session → read again → verify same value
→ verify runtime behavior. Never declare a persistence bug fixed from an
in-memory state test alone.

## 10. Delete/refactor = zero-reference evidence

Repo-wide stale-reference scan for removed files, functions, input IDs,
states, endpoints, job types, compatibility paths. Classify remaining
hits: active | compatibility | test fixture | historical documentation.
No unexplained active references may remain.

## 11. UI removal = browser proof

Verify BOTH: old UI no longer exists AND the replacement workflow
actually works end-to-end (e.g. Not-placed asset appears in Active
Inventory → operator edits rack/RU → save persists → Rack View updates).

## 12. Test both directions of a data contract

backend → UI AND UI → backend (e.g. changing profile in UI reaches the
correct service, changes state, and the UI reflects the final profile).

## 13. Full application regression

After targeted tests: syntax/parse, affected unit tests, related
subsystem tests, API/integration tests, browser fixture/full-click
verification, cops-sanity-check, the comprehensive browser suite.
Green module tests are not sufficient.

## 14. Test something outside the changed module

Every nontrivial change needs ≥1 regression test from a different
subsystem that consumes/interacts with it (inventory change → rack view
browser test + export/API test; job engine change → jobs UI browser test
+ API test; profile change → agent detector test + rack renderer +
browser profile display).

## 15. Fixture-first

All automated verification uses: isolated worktree, fixture config,
temporary DB, temporary racks.csv, mock Agents, synthetic fleet,
Playwright fixture. Never use production as the integration test. If the
production service sources the repo directly: STOP editing that
checkout; use an isolated worktree. A successful live observation does
NOT replace automated regression. Order: unit → integration/API →
browser fixture → software-wide regression → manual canary if required.

## 16. Wiring regressions get permanent tests

When a real wiring bug is found (button without observer, wrong input
ID, stale selector, output never included in UI, endpoint never called,
state reloaded old value, hidden module never initialized) — add a
permanent regression test. Do not fix without coverage.

## Completion gate

Before declaring ANY nontrivial change complete, answer YES with
evidence:

- [ ] New/changed source actually loaded?
- [ ] All direct consumers updated?
- [ ] Indirect/shared-contract consumers checked?
- [ ] API contract verified?
- [ ] Persistence verified after reload (if applicable)?
- [ ] UI actually wired?
- [ ] Real browser workflow exercised?
- [ ] ≥1 cross-module consumer tested?
- [ ] Broader software-wide regression run?
- [ ] Stale references searched?
- [ ] Docs/rules updated?
- [ ] Zero unexplained console/page errors?

Any required NO → TASK IS NOT COMPLETE. Report PARTIALLY VERIFIED or
VERIFICATION INCOMPLETE — never DONE/COMPLETE/FIXED/PRODUCTION READY.

## Required completion report format

```
SOFTWARE-WIDE IMPACT      affected contracts, affected consumers
WIRING EVIDENCE           source registration, UI→backend, backend→UI
TARGETED TESTS            results
CROSS-MODULE TESTS        results
BROWSER EVIDENCE          exact workflow, assertions, console/page errors
STALE-REFERENCE AUDIT     search terms, remaining active references
FULL REGRESSION           result
UNVERIFIED                anything not tested (do not hide skips)
```

Evidence must be actual: test names, assertion counts, browser results,
API statuses, search results, rendered DOM observations, save/reload
results, query counts. Never write "should work" / "appears wired" /
"likely fixed" / "module test passed so UI should work".

---

NO MODULE-ONLY COMPLETION CLAIMS
UI WIRING REQUIRES BROWSER EVIDENCE
SHARED CONTRACTS REQUIRE ALL-CONSUMER REVIEW
PERSISTENCE REQUIRES SAVE-RELOAD EVIDENCE
REMOVALS REQUIRE SOFTWARE-WIDE STALE-REFERENCE AUDIT
EVERY NONTRIVIAL CHANGE REQUIRES CROSS-MODULE REGRESSION
COPS GREEN REQUIRES SOFTWARE-WIDE EVIDENCE
