# Rule: Dedicated SIF per OOD Interactive App

**Every Batch Connect app runs from its own dedicated immutable SIF.
The SIF IS the application runtime. `/scratch` holds mutable user data
only. `$TMPDIR` holds ephemeral session state only.**

Do not run app services (web servers, IDEs, proxies, daemons) directly
on the compute-node host, and do not share one SIF (`datasci`,
`rshiny`, `imaging`) as the runtime for many unrelated apps. A shared
image may be a *build base*; the runtime must be
`/scratch/markov3/users/$USER/containers/sif/<app>.sif`.

## The contract

```
BUILD TIME                          RUN TIME
    |                                   |
app + runtime + all dependencies        |
    |                                   |
    v                                   v
 APP.sif  ──apptainer exec──►  create scratch dirs
 immutable                       start backend
                                 start Apache TLS
                                 health check
                                 READY
        |                 |
     $TMPDIR          /scratch
   ephemeral state    user state only
```

- **SIF** = app binaries/source + interpreter(s) + packages + R libs +
  Node + Java + Apache/mod_ssl + openssl + curl + bash + fonts +
  config templates + loading page + health/supervision scripts +
  `/opt/ood` common layer + `/opt/app/start-backend.sh`.
- **`/scratch/markov3/users/$USER/apps/<app>/`** = user-expandable
  state only: `data/ output/ projects/ uploads/ workspace/ models/
  history/ database/ artifacts/ plugins-user/ extensions-user/`.
- **`$TMPDIR/markov3-ood/`** = ephemeral only: Apache pid/logs, TLS
  key/cert, `ready` marker, Unix sockets, D-Bus, XDG_RUNTIME_DIR,
  generated configs.
- **sqlite on NFS is forbidden for live DBs** — `webui.db`-style sqlite
  in WAL mode cannot take cross-host shm locks (`sqlite3.OperationalError:
  locking protocol`), and a crashed session leaves poisoned `-shm`/`-wal`
  on scratch that kills the next session's migrations. Pattern (see
  `chatoss/template/start-backend.sh`): keep the live DB under
  `$TMPDIR`, seed it from `$APP_STORE/data` at start (drop any copied
  `-shm`), and checkpoint back every ~60s with `VACUUM INTO` — never raw
  `cp` of a live WAL db, and never copy `-shm`/`-wal` files (they carry
  host-local lock state). Apps with scratch sqlite: chatoss, openwebui,
  mlflow (fixed via `template/start-backend.sh` overrides); galaxy
  (same exposure — apply the pattern when touched).

**Forbidden at session launch** — these belong in the `.def` `%post`:
`pip install`, `micromamba/conda install|create`, `R install.packages()`,
`BiocManager::install()`, `npm install`, `dnf/yum/apt install`,
`curl … | bash` installers, `git clone` of application source,
environment creation of any kind. No Python/R envs on scratch
(`/scratch/.../env`, `venv`, `rlib` are retired patterns).

## Required pattern

1. `submit.yml.erb` — `script_wrapper` under `batch_connect:` (never
   under `script:`) writes `container.sh`, sets `APPTAINER_BIND`, and
   ends with `apptainer exec [--nv] <app>.sif /bin/bash container.sh`
   (never `run` — the SIF runscript wraps args in `/bin/bash`, which
   turns `run sif /bin/bash x` into `/bin/bash /bin/bash x` → ENOEXEC
   "cannot execute binary file"; `exec` forwards args verbatim and still
   applies `%environment`).
2. `before.sh.erb` — allocates ports via `find_port` and re-draws on
   collision. **Basic template:** `port`/`OOD_PORT` (0.0.0.0 OOD-facing
   proxy), `TLS_PORT` (Apache, loopback), `BACKEND_PORT` (app,
   loopback). **VNC template: `port` is RESERVED** — OOD assigns
   `port = 5900+display` (the Xvnc RFB port) before sourcing
   `before.sh`, and websockify proxies to `localhost:$port`. Never
   `export port=` in a vnc app's `before.sh` — use `OOD_PORT`/
   `TLS_PORT`/`BACKEND_PORT` only, or noVNC stalls at "Connecting…"
   (websockify ends up proxying the HTTP chain instead of the RFB
   server; verified breakage in chatoss/openwebui).
3. `template/script.sh.erb` — thin wrapper: sets `APP_NAME`,
   `APP_STORE`, `APP_HEALTH_URL`, `APP_BACKEND_CMD`, scratch/XDG dirs,
   then `exec /opt/ood/bin/start-web.sh`.
4. `start-web.sh` (baked) — starts backend on `127.0.0.1:BACKEND_PORT`,
   generates session TLS cert under `$TMPDIR`, starts Apache on
   `127.0.0.1:TLS_PORT`, starts `proxy.py` on `0.0.0.0:OOD_PORT`, polls
   the real health URL, writes `T0`–`T4` timing + the `ready` marker.
5. Chain: `browser → OOD /rnode/ → proxy.py :OOD_PORT → Apache TLS
   :TLS_PORT → backend 127.0.0.1:BACKEND_PORT`. The backend is never
   the OOD-facing service. Never hard-code 443 — jobs share the node
   network namespace.
6. **Loading gate** — Apache serves the baked loading page until
   `$TMPDIR/markov3-ood/ready` exists; the page polls `/__ood_ready`
   and auto-transitions. Users never see blank/Bad Gateway.
7. **Self-signed session cert** — generated per session under
   `$TMPDIR` (SAN: localhost, 127.0.0.1, hostname). Never bake a
   private key into a shared SIF. The proxy intentionally skips
   verification on this hop.
8. **Supervision** — backend + Apache + proxy supervised; a critical
   process death logs, kills siblings, exits non-zero. No
   `sleep infinity`.

## Bind-mount rules

- Bind only: `$PWD`, `$HOME`, `/scratch`, `$TMPDIR`, Slurm bits when
  terminal job control is required, `--nv` + NVIDIA libs for GPU.
- **Never bind `/usr/local`** into app containers — it masks image
  binaries (the ollama shadowing incident). Exception: licensed host
  apps (matlab, mathematica, ansys, chimerax) document the specific
  host path they need.
- Slurm binds (`/etc/slurm`, `/var/run/munge`, slurm bins + libmunge)
  only when the in-container terminal runs `squeue`/`sbatch`.

## Interactive shells

- Terminal-capable SIFs ship `/bin/bash`, bash-completion, coreutils,
  procps-ng, util-linux, less, which, hostname, findutils.
- Integrated terminals exec
  `/bin/bash --noprofile --rcfile /etc/markov3/bashrc -i` — never trust
  host `$SHELL`/`~/.bashrc`. Optional user rc:
  `/scratch/.../shell/bashrc` sourced *after* the baked defaults.
- Prompt shows container context: `[user@host:app ~/dir]$`.
- `markov-hostinfo` prints hostname/FQDN/job/app/GPU/cwd diagnostics.
- Singularity leaks `PS1="Singularity> "` — the baked bashrc fixes it.

## AI/GPU rules

- `subcategory: AI` apps (Open WebUI, ChatOSS, Code Server AI) get a
  session-local Ollama on a `find_port` loopback port, `markov_gpu`,
  `num_gpu ≥ 1`, `--nv`, models under
  `/scratch/.../apps/<app>/models`, `OLLAMA_KEEP_ALIVE=-1`.
- `AI Infrastructure` (vLLM, Ray) are their own backends — never spawn
  Ollama. vLLM requires GPU + a test inference in its readiness gate.
- `Machine Learning`/`Data Science` (MLflow, TensorBoard, Label
  Studio, Streamlit) need no chat backend or GPU.

## Remaining rules

- **Kiosk** — single-app desktops (matlab, mathematica, paraview,
  relion, qgis, ansys_workbench) run `xfwm4` + `xfsettingsd` only, no
  panel/desktop/session; `wmctrl` watchdog maximizes real windows;
  a `vnc-loading.sh` full-screen loader shows until the app window
  maps. App exit ends the session.
- **No-FUSE** — no FUSE mounts on compute nodes; extract AppImages.
- **Idempotency** — first launch copies any baked seed DB
  (`/opt/app/seed/` → `apps/<app>/database/`); later launches reuse
  user data. Seed DBs contain no identity/secrets/machine state.
- **Builds** — all container infrastructure lives on **scratch** at
  `$BUILD_ROOT=/scratch/markov3/users/$USER/containers` (the repo holds
  no container build tree — the old `containers/` directory was removed;
  home quota is ~47 GiB and cannot host SIFs or workspaces):
  - `definitions/<app>/<app>.def` — per-image defs
  - `sources/common/` — the `/opt/ood` common layer (proxy.py,
    start-web.sh, supervise.sh, loading page, cert gen, bashrc,
    markov-hostinfo, VERSION); `sources/apps/<app>/` — per-app
    `%files` payloads (`backend.sh`, `post.sh`, aux `.py`)
  - `payload/apache/root/` — pre-staged Apache tree `%files`-injected
    into web images (never `dnf` in `%post` — rpm payload unpack fails
    `cpio: ENOTTY` under `unshare -Ur` on Lustre)
  - `build/<app>/` — per-app workspaces (extracted rootfs,
    `common-src/` staged copies, node-local post+pack)
  - `sif/` — deployed images, the runtime source every
    `submit.yml.erb` references; publish via atomic `.tmp` rename
  - `work/`, `tmp/`, `cache/`, `logs/`, `runtime/` — build scratch
  - `BUILD_REPORT.md` — the extract→node-local-chroot→mksquashfs→sif
    pipeline details; `APP_IMAGE_MAP.md`, `manifest.tsv` — app→image map
  Build workspaces stay on scratch (`$BUILD_ROOT/build/<app>`,
  `APPTAINER_TMPDIR` inside it); resumable and inspectable without SSH.
  Never SSH to compute nodes — use `squeue`/`sacct`/scratch logs only.
  Base images carry their own `build-local-inner.sh` + `post.sh` inside
  `definitions/<base>/` (extract base → rsync rootfs to node-local
  `$SLURM_TMPDIR` → `unshare -Urmpf` chroot post → `mksquashfs
  -all-root` → `sif add/setprim` → deploy). Traps that have bitten:
  (1) rpm payload unpack dies `cpio: ENOTTY` → Apache payload is
  `%files`-injected, never `dnf`. (2) transient `ESTALE`/extraction
  `ENOENT` races under load → retry once, then resubmit. Stage the
  common layer into `build/<app>/common-src/` per build (node-local
  Lustre caches have served hours-old `common/` files into `%files` —
  fresh inodes are the only guarantee) and keep the `%post` `VERSION`
  check. (3) **app SIF must never share its base's name** — an app
  published to `sif/<app>.sif` that also `From:`s `sif/<app>.sif`
  rebuilds from its own previous image; `%files <dir> /opt/ood` then
  nests at `/opt/ood/common/` and every subsequent build is subtly
  wrong. Bases are named `bc_*`/`rshiny`/`datasci`/… — never emit a
  `From:` matching the output name. (4) **dangling absolute symlinks**
  in `%files` sources (`env/bin/python -> /opt/py311/…`) fail
  `cp: cannot stat` on the host — remove them from the staged source
  and recreate with `ln -sf` in `%post` where the target exists.
  Publish to `sif/` via atomic `.tmp` rename; promote to
  `/usr/local/ha/containers/markov3/` for prod. Never `kill -9` an
  `apptainer build` whose `cwd` is under `build/` — check the Slurm job
  is actually dead first (scancel leaves unshare'd children briefly).

---

# Rule: COPS Software-Wide Change Verification

**Applies to every COPS change.** A change is NOT complete merely because
the edited module parses, its unit test passes, its local API handler
works, or the function returns the expected value. MODULE-ONLY
VERIFICATION IS INSUFFICIENT. Every change must prove it is correctly
WIRED into the whole COPS application and does not break software
outside the edited module.

```
CHANGE → TRACE ALL CONSUMERS → VERIFY WIRING → VERIFY INTEGRATION →
VERIFY UI (if user-visible) → SOFTWARE-WIDE REGRESSION → PROVIDE
EVIDENCE → ONLY THEN CALL IT COMPLETE
```

No evidence → NOT VERIFIED. Module test only → NOT COMPLETE.

## The rules

1. **Software-wide impact analysis required.** Before editing, search
   the whole repo for the function name, API route, event/input ID,
   output ID, database field, config key, state name, job type,
   capability, CSS class, JS event, source/import registration, doc
   references, tests. Identify producers, consumers (UI/API/database/
   background jobs/caches/read models/reports/exports/docs/
   compatibility paths). A function is not isolated because it lives in
   one file.
2. **Verify source/load wiring.** Prove new/moved code is actually
   loaded: `R/app_sources.R`, `app.R`, `source(...)`, imports, JS/CSS
   includes, worker/CLI bootstrap, API router registration. A file on
   disk is not evidence COPS uses it — prove it is sourced, ordered
   correctly, and resolved by a runtime consumer.
3. **Verify backend → API → UI wiring end-to-end.** UI control →
   browser event → Shiny input/JS request → server observer/API route →
   service/helper → DB/file/runtime action → response → UI refresh →
   rendered final state. Every link verified; never stop at "backend
   works" or "button exists".
4. **UI controls must be proven wired.** Element in rendered DOM,
   correct ID, listener registered, Shiny input reaches server, observer
   fires, authorization gate correct, backend executes, response
   returns, UI updates, state survives reload. JS controls: no stale
   selector, no duplicate handler, no recursive loop, no uncaught
   Promise, no console error.
5. **UI change requires real browser evidence** — the isolated COPS
   browser fixture / Playwright. Exercise the actual click path. Static
   source inspection does not count.
6. **Backend change still requires UI-consumer audit** — search every
   UI/API consumer of the changed contract (renderers, filters, badges,
   drawers, reports, exports, API responses, JS, browser tests). No UI
   impact must be proven by repo-wide search and stated explicitly.
7. **Shared contract change = test all consumers.** Shared contracts:
   asset/profile fields, racks.csv, jobs schema/state, Agent heartbeat,
   inventory_rows, permissions, API response envelopes, cache
   generation, notification state, rack/node telemetry, route/session
   contracts. Enumerate, update, and test every affected consumer.
8. **Database/file change verification.** Writer, reader, migration,
   existing-data compatibility, cache/read-model refresh, reload,
   export, API, UI rendering. Test write → close/reopen → read →
   render/use — an INSERT succeeding is not enough.
9. **Save/persistence = round-trip.** change → save → reload
   process/session → read again → same value → runtime behavior. Never
   declare a persistence fix from in-memory state alone.
10. **Delete/refactor = zero-reference evidence.** Repo-wide
    stale-reference scan; classify remaining hits (active /
    compatibility / test fixture / historical doc). No unexplained
    active references may remain.
11. **UI removal = browser proof of BOTH** the old UI being gone AND
    the replacement workflow working (e.g. Not-placed asset → Active
    Inventory → edit rack/RU → save persists → Rack View updates).
12. **Test both directions of a data contract** — backend → UI AND
    UI → backend.
13. **Full application regression required** — syntax/parse, affected
    unit tests, related subsystem tests, API/integration tests, browser
    fixture/full-click verification, cops-sanity-check, the
    comprehensive browser suite.
14. **Test something outside the changed module** — at least one
    regression test from a different consuming subsystem.
15. **Evidence must be actual** — test names, assertion counts, browser
    results, API statuses, search results, rendered DOM observations,
    save/reload results. Never "should work" / "appears wired" /
    "likely fixed" / "module test passed so UI should work".
16. **No pass claim after partial verification** — report PARTIALLY
    VERIFIED or VERIFICATION INCOMPLETE; never DONE/COMPLETE/FIXED/
    PRODUCTION READY.
17. **Fixture-first** — isolated worktree, fixture config, temporary DB,
    temporary racks.csv, mock Agents, synthetic fleet, Playwright
    fixture. Never production as the integration test. Live observation
    does not replace automated regression; order is unit →
    integration/API → browser fixture → software-wide regression →
    manual canary if required.
18. **Never modify live while verifying source** — if production
    sources the repo/worktree directly, STOP and use an isolated
    worktree.
19. **Wiring regressions get permanent tests** — button without
    observer, wrong input ID, stale selector, output never rendered,
    endpoint never called, stale value on reload, uninitialized hidden
    module: fix + permanent coverage.
20. **Current inventory refactor gate** — prove: Agent heartbeat →
    inventory dirty marker → coalesced live sync → racks.csv write →
    inventory_rows refresh → Active Inventory API → Active Inventory
    browser table → Bulk Edit → save → racks.csv → Rack View. Plus:
    export CSV reads synchronized racks.csv; profile changes reach
    racks.csv; offline rows unchanged; new Agent becomes Not placed;
    placing it in Bulk Edit makes it appear in Rack View; removed
    Unracked/identity-conflict UI has zero active wiring.
    `test-inventory-live-truth.R` alone is not completion evidence.

## Completion gate

All must be YES with evidence before declaring a nontrivial change
complete: source loaded; direct consumers updated; indirect/shared
consumers checked; API contract verified; persistence verified after
reload if applicable; UI wired; real browser workflow exercised; ≥1
cross-module consumer tested; broader regression run; stale references
searched; docs/rules updated; zero unexplained console/page errors.
Any required NO → NOT COMPLETE.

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

---

NO MODULE-ONLY COMPLETION CLAIMS
UI WIRING REQUIRES BROWSER EVIDENCE
SHARED CONTRACTS REQUIRE ALL-CONSUMER REVIEW
PERSISTENCE REQUIRES SAVE-RELOAD EVIDENCE
REMOVALS REQUIRE SOFTWARE-WIDE STALE-REFERENCE AUDIT
EVERY NONTRIVIAL CHANGE REQUIRES CROSS-MODULE REGRESSION
COPS GREEN REQUIRES SOFTWARE-WIDE EVIDENCE
