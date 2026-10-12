# Open OnDemand Application Standard

This document defines the mandatory architecture, runtime, packaging, security, storage, startup, and testing rules for all Open OnDemand interactive applications in this repository.

These rules apply to all new applications and to existing applications when they are migrated or repaired.

---

# 1. Core Principle

Every Open OnDemand interactive application must be designed as an **immutable application appliance**.

```text
BUILD TIME
    |
    +-- application
    +-- application runtime
    +-- dependencies
    +-- web server if required
    +-- shell tools
    +-- health checks
    |
    v
APP.sif
immutable
    |
    v
RUN TIME
    |
    +-- $TMPDIR
    |     ephemeral session state
    |
    +-- /scratch
          mutable user data only
```

The runtime rule is:

```text
SIF = application + runtime + dependencies

/scratch = user-created or user-expandable data

$TMPDIR = session-only state
```

Interactive sessions must never perform software installation.

---

# 2. One Application = One SIF

Every Batch Connect application must have its own dedicated SIF.

Examples:

```text
mlflow.sif
galaxy.sif
ray.sif
vllm.sif
qgis.sif
relion.sif
shinymethyl.sif
idep.sif
shinygo.sif
start.sif
openwebui.sif
chatoss.sif
jupyter.sif
tensorboard.sif
codeserver.sif
```

Shared base images may be used during build time.

Shared runtime images must not be used for unrelated applications.

For example, do not make several applications directly depend on:

```text
datasci.sif
rshiny.sif
imaging.sif
```

as their final production runtime.

They may be retained only as build bases if useful.

---

# 3. Standard Container Source Layout

Application container definitions should use:

```text
containers/apps/<app>/
├── app.def
├── build.sh
├── smoke-test.sh
└── README.md
```

The corresponding OOD application should use:

```text
<app>/
├── form.yml
├── manifest.yml
├── info.html.erb
├── submit.yml.erb
├── view.html.erb
└── template/
    ├── before.sh.erb
    └── script.sh.erb
```

Additional files may be added when technically required.

---

# 4. Everything Required to Run the App Must Be Baked

The SIF must contain all application runtime requirements.

Depending on the application this may include:

```text
application binaries
application source
Python
Python virtual environment
Python packages
R
R packages
Node.js
Node modules
Java
Qt
GTK
Mesa
X11 libraries
fonts
Apache
OpenSSL
curl
bash
bash-completion
health-check utilities
application configuration templates
loading-page assets
startup scripts
proxy helpers
```

Do not download or install them during an OOD session.

---

# 5. Runtime Installation Is Forbidden

The following must not occur during normal interactive startup:

```bash
pip install
python -m venv
micromamba create
conda create
conda install
mamba install
Rscript install.packages(...)
BiocManager::install(...)
npm install
npm ci
dnf install
yum install
apt install
git clone
curl installer | bash
```

These operations belong in the image build process.

If an application requires one of these during normal startup, the application is not production-ready.

---

# 6. Application Environments Belong Inside the SIF

Python, R, Conda, Mamba, Node, or application-specific environments must be immutable parts of the SIF.

Preferred patterns:

```text
/opt/app/
/opt/app/bin/
/opt/app/venv/
/opt/app/python/
/opt/app/R/
/opt/app/R/library/
/opt/app/node/
/opt/app/extensions/
```

Application-specific examples:

```text
/opt/mlflow/venv
/opt/galaxy/venv
/opt/vllm/venv
/opt/ray/venv
/opt/qgis/env
/opt/relion/env
```

Do not create runtime environments under:

```text
$HOME
/scratch
```

during an interactive session.

---

# 7. Scratch Is for Mutable User State Only

The standard persistent user path is:

```text
/scratch/markov3/users/${USER}/apps/<app>/
```

Only data that changes or grows during user activity belongs there.

Examples:

```text
data/
output/
projects/
workspace/
uploads/
artifacts/
database/
history/
models/
user-plugins/
user-extensions/
checkpoints/
```

Example:

```text
/scratch/markov3/users/${USER}/apps/mlflow/artifacts
/scratch/markov3/users/${USER}/apps/galaxy/data
/scratch/markov3/users/${USER}/apps/qgis/projects
/scratch/markov3/users/${USER}/apps/vllm/models
```

Do not store the application runtime itself on scratch.

---

# 8. User Home Must Stay Clean

Large or expandable application state should not be physically stored in `$HOME`.

Avoid:

```text
$HOME/.conda
$HOME/.cache/<large-app>
$HOME/.local/lib/python*
$HOME/R/
$HOME/.local/share/<large-runtime>
```

If an application requires a historical path under `$HOME`, use a symlink to the real scratch location only when necessary.

Example:

```text
$HOME/.local/share/ondemand/mlflow
    ->
/scratch/markov3/users/$USER/apps/mlflow
```

The real data must remain on scratch.

---

# 9. `$TMPDIR` Is for Ephemeral Session State

Session-only operating state belongs under `$TMPDIR`.

Examples:

```text
PID files
Unix sockets
D-Bus sockets
XDG_RUNTIME_DIR
temporary logs
temporary Apache configuration
temporary Apache PID
temporary self-signed certificate
temporary TLS private key
temporary machine-id
readiness markers
session-generated configuration
```

Recommended:

```text
$TMPDIR/markov3-ood/<app>/
├── apache/
├── tls/
├── run/
├── logs/
└── r
```

---

# 10. Web Applications Use the Standard 3-Port Chain

```text
browser
  -> OOD /rnode/
  -> proxy.py        0.0.0.0:$OOD_PORT    (port in connection.yml)
  -> Apache TLS      127.0.0.1:$TLS_PORT
  -> app backend     127.0.0.1:$BACKEND_PORT
```

- `before.sh.erb` allocates all three ports via `find_port` and re-draws
  on collision.
- `script.sh.erb` is a thin wrapper: export `APP_NAME`, `APP_STORE`,
  `APP_HEALTH_URL`, `APP_BACKEND_CMD`, then `exec /opt/ood/bin/start-web.sh`.
- The backend never binds the OOD-facing port. Never hard-code 443 —
  jobs share the node network namespace.
- Apache serves the baked loading page until
  `$TMPDIR/markov3-ood/ready` exists; the page polls `/__ood_ready`
  and auto-transitions. Users must never see a blank page or Bad
  Gateway.
- The session TLS cert is generated per session under `$TMPDIR` (SAN:
  localhost, 127.0.0.1, hostname). Never bake a private key into a
  shared SIF. The proxy intentionally skips verification on this hop.
- Backend, Apache, and the proxy are supervised together; a critical
  process death kills siblings and exits non-zero. No `sleep infinity`.
- `submit.yml.erb`: `script_wrapper` belongs under `batch_connect:`
  (never under `script:`), writes `container.sh`, sets `APPTAINER_BIND`,
  and ends with `apptainer exec [--nv] <app>.sif /bin/bash container.sh`
  — never `run`. A SIF runscript that wraps args in `/bin/bash` turns
  `run sif /bin/bash x` into `/bin/bash /bin/bash x` → ENOEXEC
  "cannot execute binary file".
- `export host` must not depend on binaries that may be missing from the
  image: prefer `export host="${HOSTNAME%%.*}"` (bash built-in) or
  `hostname` with a fallback. An empty `host` produces `/rnode//<port>/`
  and OOD returns 404 (observed: jupyter.sif lacks `hostname`).

# 11. VNC/Desktop Applications

- `template: "vnc"`: **`port` is RESERVED** — OOD assigns
  `port = 5900 + display` (the Xvnc RFB port) before sourcing
  `before.sh`, and websockify proxies `localhost:$port`. Never
  `export port=` in a vnc `before.sh` — use `OOD_PORT`/`TLS_PORT`/
  `BACKEND_PORT` for any in-session HTTP chain, or noVNC stalls at
  "Connecting…" while websockify proxies the wrong port.
- Kiosk desktops run `xfwm4` + `xfsettingsd` only — no panel/desktop/
  session manager; a `wmctrl` watchdog maximizes the real app window;
  app exit ends the session.
- Software GL for GUI apps: `LIBGL_ALWAYS_SOFTWARE=1` unless the app
  requests a GPU.
- **devindesktop is the sanctioned native exception** — it runs on the
  compute host with NO container (payload:
  `/scratch/markov3/users/devin-runtime/Devin`; VNC/XFCE/websockify:
  `/scratch/markov3/users/vnc-runtime`). It is excluded from
  catalog-wide container edits: never add it to SIF rebuild waves,
  def-generation loops, common-layer `%files` syncs, or per-app SIF
  audits. Its submit.yml.erb deliberately references no `.sif`.

# 12. sqlite on NFS Is Forbidden for Live Databases

`sqlite3.OperationalError: locking protocol` — WAL-mode sqlite cannot
take cross-host shm locks on NFS/scratch, and a crashed session leaves
poisoned `-shm`/`-wal` files that kill the next session's migrations.

Pattern (see `openwebui/template/start-backend.sh`):

```text
live DB on $TMPDIR/markov3-ood/<app>-db/
  -> seed from $APP_STORE at start (drop copied -shm)
  -> checkpoint back every ~60s with VACUUM INTO
  -> final flush on TERM via trap
```

Never raw `cp` a live WAL database, and never copy `-shm`/`-wal` files
— they carry host-local lock state. Apps using this pattern: chatoss,
openwebui, mlflow, galaxy (via `template/start-backend.sh` overrides —
fold into the baked `/opt/app/start-backend.sh` at next rebuild).

# 13. Bind-Mount Rules

- Bind only: `$PWD`, `$HOME`, `/scratch`, `$TMPDIR`, Slurm bits when
  in-container job control is required, `--nv` + NVIDIA libs for GPU.
- Never bind `/usr/local` into app containers — it masks image
  binaries (the ollama shadowing incident). Licensed host apps
  (matlab, mathematica, ansys, chimerax) document the specific host
  path they need.

# 14. Interactive Shells

- Terminal-capable SIFs ship `/bin/bash`, bash-completion, coreutils,
  procps-ng, util-linux, less, which, hostname, findutils.
- Integrated terminals exec
  `/bin/bash --noprofile --rcfile /etc/markov3/bashrc -i` — never trust
  host `$SHELL`/`~/.bashrc`.
- Prompt shows container context: `[user@host:app ~/dir]$`.

# 15. AI/GPU Rules

- `subcategory: AI` apps (Open WebUI, ChatOSS, Code Server AI) get a
  session-local Ollama, `markov_gpu`, `num_gpu >= 1`, `--nv`, models
  under `/scratch/.../apps/<app>/models`, `OLLAMA_KEEP_ALIVE=-1`.
- Apps with a compiled-in backend endpoint must run the session backend
  on that port (ChatOSS expects Ollama on 127.0.0.1:11434 — prefer the
  fixed port, fall back only if already bound).
- `AI Infrastructure` (vLLM, Ray) are their own backends — never spawn
  Ollama.

# 16. Build Flow

```sh
sbatch -J build-<app> containers/build-app.slurm <app>
```

All build inputs live on scratch at
`$BUILD_ROOT=/scratch/markov3/users/mxa1026/containers`:

```text
definitions/<app>/<app>.def   canonical per-image defs
sources/common/               /opt/ood common layer
sources/apps/<app>/           per-app %files payloads (backend.sh, post.sh)
payload/apache/root/          pre-staged Apache tree for web images
build/<app>/                  per-app workspaces
sif/<app>.sif                 output + .sha256
logs/<app>/build.log          build log
```

Hard-won build rules:

- **`APPTAINER_TMPDIR` must be node-local** (`${SLURM_TMPDIR:-/tmp}`).
  Base-image extraction creates hardlinks; Lustre cannot create
  hardlinks under `unshare -Ur` (`create_inode: ENOENT`, deterministic
  failure — bc_rstudio hit this).
- **xattr-bearing base images can deadlock** apptainer's
  `unsquashfs -user-xattrs` under `unshare -Ur` (bc_rstudio stalled at
  0 write progress). Repair recipe: extract the squashfs directly
  (`unsquashfs -o <offset> -no-xattrs`, offset from `sif list`), repack
  with `mksquashfs -all-root -no-xattrs`, reassemble via
  `sif new` + `sif add --datatype 4 --parttype 1 --partfs 1
  --partarch 2 --groupid 1` + `sif setprim 1` (see
  `sif/bc_rstudio_noxattr.sif`).
- **`%files` sources must contain no dangling symlinks** — `cp -fLr`
  fails the whole build on `cannot stat` (galaxy-runtime test/doc
  links, vllm-runtime's `env/bin/python`). Audit before building:
  `find -L <src> -type l`.
- **`%files <dir> /` lands the dir at `/root/`** — the destination is
  the *parent*, so to merge a payload tree at FHS paths stage it under
  `/opt/<app>-root` and `cp -a /opt/<app>-root/. /` in `%post`
  (openscience def). Same pattern as `payload/apache/root`.
- **A `%files` copy into `/tmp` does not survive into `%post`** — the
  build mounts a tmpfs over `/tmp` before `%post` runs, so `rpm2cpio
  /tmp/x.rpm` fails with "No such file". Pre-extract archives into the
  sources tree on the host and `%files` the extracted root.
- **Build-host sanity checks must be device-agnostic** — `vllm
  --version` infers GPU device type and fails on CPU-only build nodes;
  use `python -c 'import vllm'` instead. Same for any CLI that probes
  hardware.
- The builder stages `sources/common` fresh into
  `build/<app>/common-src/common` per build (Lustre client caching has
  served stale copies); defs may reference either path.
- Retry once on transient Lustre errors; then fail loudly.

# 17. Verification Standard

A repair is not done until verified end-to-end, not just statically:

- Launch a real session (dashboard or staged `job_script_content.sh`
  emulation via `sbatch`) and capture `connection.yml`, `output.log`,
  and the readiness line.
- Web apps: `/__ood_ready` 200 AND `/` 200 through `OOD_PORT`; check
  `connection.yml` has a non-empty `host`.
- VNC apps: WebSocket `101 Switching Protocols` + `RFB 003.008` banner
  through the websockify port, and `wmctrl -l` shows the app window.
- Persistence: write through the session, confirm the checkpoint lands
  on scratch (for sqlite: `journal_mode=delete`, single clean file).
- Stale-reference audit after any removal: repo docs, build defs,
  dev symlinks in `~/ondemand/dev/`, scratch `definitions/`, `sources/`,
  `sif/` artifacts.
