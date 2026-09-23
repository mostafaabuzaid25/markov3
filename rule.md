# Rule: Dedicated SIF per OOD Interactive App

**Every Batch Connect app runs from its own dedicated immutable SIF.
The SIF IS the application runtime. `/scratch` holds mutable user data
only. `$TMPDIR` holds ephemeral session state only.**

Do not run app services (web servers, IDEs, proxies, daemons) directly
on the compute-node host, and do not share one SIF (`datasci`,
`rshiny`, `imaging`) as the runtime for many unrelated apps. A shared
image may be a *build base*; the runtime must be `containers/sif/<app>.sif`.

## The contract

```
BUILD TIME                          RUN TIME
    |                                   |
app + runtime + all dependencies        |
    |                                   |
    v                                   v
 APP.sif  ──apptainer run──►  create scratch dirs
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

**Forbidden at session launch** — these belong in the `.def` `%post`:
`pip install`, `micromamba/conda install|create`, `R install.packages()`,
`BiocManager::install()`, `npm install`, `dnf/yum/apt install`,
`curl … | bash` installers, `git clone` of application source,
environment creation of any kind. No Python/R envs on scratch
(`/scratch/.../env`, `venv`, `rlib` are retired patterns).

## Required pattern

1. `submit.yml.erb` — `script_wrapper` under `batch_connect:` (never
   under `script:`) writes `container.sh`, sets `APPTAINER_BIND`, and
   ends with `apptainer run [--nv] <app>.sif /bin/bash container.sh`.
2. `before.sh.erb` — allocates **three** ports via `find_port`:
   `port`/`OOD_PORT` (0.0.0.0 OOD-facing proxy), `TLS_PORT` (Apache,
   loopback), `BACKEND_PORT` (app, loopback). Re-draw on collision.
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
- **Builds** — build workspaces live on **scratch**
  (`$BUILD_ROOT/build/<app>`, `APPTAINER_TMPDIR` inside it); resumable
  and inspectable without SSH. Never SSH to compute nodes — use
  `squeue`/`sacct`/scratch logs only. Two Lustre-under-`unshare -Ur`
  failure modes matter: (1) **rpm payload unpack dies**
  `cpio: open failed - Inappropriate ioctl` → web images never run
  `dnf` in `%post`; a pre-staged Apache file tree
  (`containers/payload/apache/root`) is `%files`-injected to
  `/opt/apache-payload` and merged by `%post` (`chmod u+w` target dirs +
  `cp -a --remove-destination` — some bases ship read-only
  dirs/files). (2) transient `ESTALE`/extraction `ENOENT` races under
  load → `build-app.slurm` retries once, then resubmit. Pass the def
  content via `--export=DEFB64=$(base64 -w0 <def>)` so the job builds
  exactly what was submitted (staged-def/regen races have happened), and
  the common layer via `COMMONB64=$(tar czf - -C containers common |
  base64 -w0)` — `build-app.slurm` extracts it to
  `build/<app>/common-src/`, the def `%files` copies from there, and the
  `%post` `VERSION` check fails the build if the copy is stale anyway.
  Node-local Lustre caches have served hours-old `common/` files into
  `%files` — fresh inodes are the only guarantee. Two more traps: (3)
  **app SIF must never share its base's name** — an app published to
  `sif/<app>.sif` that also `From:`s `sif/<app>.sif` rebuilds from its
  own previous app image; `%files <dir> /opt/ood` then nests at
  `/opt/ood/common/` (existing-dir semantics) and every subsequent
  build is subtly wrong. Bases are named `bc_*`/`rshiny`/`datasci`/… —
  `emit` in `gen.sh` must never use the app's own name. (4) **dangling
  absolute symlinks** in `%files` sources (`env/bin/python ->
  /opt/py311/…`) fail `cp: cannot stat` on the host — remove them from
  the staged source and recreate with `ln -sf` in `%post` where the
  target exists.
  Publish to `/scratch/markov3/users/mxa1026/containers/sif/` via
  atomic `.tmp` rename; promote to `/usr/local/ha/containers/markov3/`
  for prod. Never `kill -9` an `apptainer build` whose `cwd` is under
  `build/` — check the Slurm job is actually dead first (scancel
  leaves unshare'd children briefly).
