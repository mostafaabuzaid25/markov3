# Rule: Container-First for OOD Interactive Apps

**All interactive apps in this repo MUST run their service inside the
Singularity/Apptainer container via `batch_connect script_wrapper`.**

Do not run app services (web servers, IDEs, proxies, daemons) directly
on the compute-node host. The container is the app's runtime; the host
only provides Slurm, the Singularity runtime, and bind mounts.

## Required pattern

1. `submit.yml.erb` — `script_wrapper` under `batch_connect:` (never
   under `script:`) writes `container.sh`, sets `SINGULARITY_BIND`,
   and ends with `singularity run [--nv] <image> /bin/bash container.sh`.
2. `template/script.sh.erb` — starts the service *inside* the container;
   its binaries must resolve to the image's `PATH` (or a bound path).
3. Any local reverse proxy (`proxy.py`, socat, nginx, …) also runs
   **inside the container**, reverse-proxying the container's own
   service on `127.0.0.1` (container and host share the network
   namespace — there is no port mapping to configure).
4. `before.sh.erb` still runs on the host — it allocates ports
   (`find_port`), generates secrets (`create_passwd`), and exports
   conn_params; the wrapper re-exports them inside `container.sh`.

## Why

- The image carries the app's dependencies (ollama, llama-server,
  Python 3.11 venv, pre-pulled models) — the host OS does not.
- Every app debugs identically: `container.sh` + `output.log` in the
  session dir. No "works on dev node, fails on compute node" drift.
- Host libraries/binaries can shadow image ones — e.g. binding
  `/usr/local` masks the image's `ollama`/`llama-server` and model
  loads fail. Container-first keeps the boundary explicit.

## Bind-mount rules

- Always bind `$PWD` (session dir) and the app's data paths under
  `$HOME` / `/scratch`.
- **Never bind `/usr/local`** on images that ship ollama — it masks
  `/usr/local/bin/ollama` and `/usr/local/lib/ollama`.
- Slurm binds (`/etc/slurm`, `/var/run/munge`, `/usr/lib64/slurm`,
  slurm binaries + `libmunge`/`libreadline`) are required if the
  in-container terminal should run `squeue`/`sbatch`.
- GPU jobs add `--nv` **and** the NVIDIA lib/bin binds.

## Persistent data placement

- **Models, environments, caches and any multi-MB/GB app data live on
  `/scratch`, never `$HOME`** (small quota). The app dir
  `~/.local/share/ondemand/<app>` is a symlink to
  `/scratch/markov3/users/$USER/<app>` — migrate a pre-existing real
  directory into the store on first launch, then replace with the
  symlink (see `chatoss/template/script.sh.erb` for the pattern).
- `OLLAMA_MODELS=/scratch/markov3/users/$USER/ollama/models`; staged
  extensions/runtimes under `/scratch/markov3/users/<shared>/`.
- **Container images** deploy to `/usr/local/ha/containers/` only —
  `build.slurm` must `mv` exactly the built `<name>.sif` there (build in
  Slurm's node-local `$TMPDIR`; never on /scratch — fakeroot fails on
  network FS). Nothing else gets copied to the containers dir.

## Reference implementations

- Proxy app: `cops/submit.yml.erb`
- Service-in-container: `openwebui`, `codeserver`
- VNC desktop: `openwebui/submit.yml.erb` (`template: "vnc"`)
- Desktop app in container: `chatoss/` (`fedora42-xfce.sif` — XFCE kiosk + WebKitGTK 4.1 + checksum-verified ChatOSS RPM payload)

## Dependency Resolution Rule

**The container owns the application runtime and dependencies; the OOD
host only provides what is needed to launch the container** (Slurm,
Singularity, Lmod, binds, GPU devices). Never install application
dependencies on the OOD host OS — no `pip`/`npm`/`conda`/`mamba` runs
against the host, ever. Dependencies are installed in one of two places:

- **Inside the application's container image** — declared in its
  version-controlled definition (`containers/<app>/<app>.def`,
  `requirements.txt`, `package.json`/`package-lock.json`,
  `environment.yml`). Preferred for pinned production deps — e.g.
  `containers/relion/relion.def` installs `bioconda::relion` via
  micromamba at build time so the env is immutable and reproducible.
- **Inside the app's own persistent environment, created inside the
  container** — `~/.local/share/ondemand/<app>/{env,venv}` populated at
  session start by the app script running *in* the container (flock-
  guarded, version-marked, reused across sessions). Package-manager
  invocations must name the interpreter/manager explicitly:
  `"$ENV/bin/python" -m pip install ...` (never bare `pip`), `npm`/`pnpm`
  inside the container for Node apps, `micromamba` for conda deps.

**Isolation:** each app has its own dependency boundary — never share
Python `site-packages`, Node modules, or app-specific libraries between
apps. A dep needed by two apps is installed twice, once per boundary.

When an app needs a runtime, library, compiler, Python package, CLI, or
supporting dependency, resolve it in this order:

1. **Existing module/runtime** — `module spider <pkg>`, `module avail`,
   `command -v <bin>`. If a supported module already provides the
   dependency, `module load` it. Module commands must be explicit and
   reproducible — never depend on whatever the submitting user's
   interactive shell happened to load.
2. **Existing application/container runtime** — if the app's SIF already
   provides the dependency, use that copy (e.g. `rhel9-ollama.sif`
   provides Ollama + the Open WebUI venv at `/opt/webui-venv`). Do not
   reinstall per session what the image already ships.
3. **Conda (libmamba solver) / micromamba** — when `module spider`
   finds no dep, resolve it with conda using the **libmamba** solver
   (`conda config --set solver libmamba`; the `Miniconda3` module's
   default) or standalone `micromamba`. Install target is a persistent
   env at `~/.local/share/ondemand/<app>/env` (or `/scratch` when
   large) created inside the container under `flock` with a version
   marker and reused between sessions — or baked into the image's own
   conda (`/opt/miniconda3`, `conda create -p /opt/<env> -c conda-forge
   -c bioconda '<channel>::<pkg>'`) when the dep belongs in the
   container per the core rule. Pinned Python (3.11 where the existing
   apps prove it). Never touch the user's base conda or write init
   into `~/.bashrc`/`~/.bash_profile`/`~/.profile`.
4. **Python venv + pip** — `python -m venv` under the app dir, then
   `"$ENV/bin/python" -m pip install ...` with pinned versions. Never
   `sudo pip`, system Python, `/usr`, `/usr/local`, or uncontrolled
   `pip --user`.
5. **Fail with a clear message** — if none of the above can provide the
   dependency, stop the session and say exactly what is unresolved.

There is **no sixth level**: nothing below may modify the host OS.
Prohibited at OOD runtime: `sudo`, `su`, `dnf`/`yum`/`apt`/`rpm -i`,
system `pip`, writes into `/usr`, `/usr/local`, `/lib`, `/lib64`, `/etc`,
and any replacement of system glibc or libstdc++. Package installs are
allowed only inside controlled container image builds.

```
module/runtime → container-provided dep → micromamba env → venv+pip → fail clearly
```

**Ollama-backed AI assistants (`subcategory: AI`) additionally run
GPU-only** — `markov_gpu` partition, `num_gpu ≥ 1`, `--nv` + NVIDIA
binds — see the AI→Ollama rule below. Not every AI-adjacent app needs a
GPU or a model backend: the dashboard splits AI-flavored apps into
capability-based subcategories, and each has its own requirements:

| Subcategory | Meaning | Ollama | GPU |
|---|---|---|---|
| `AI` | App's product IS chat-model inference (Open WebUI, ChatOSS, Code Server AI) | required | `markov_gpu`, `num_gpu ≥ 1` |
| `AI Infrastructure` | Model/compute backends (vLLM, Ray) | forbidden — app is its own backend | required by vLLM; optional for Ray |
| `Machine Learning` | ML tooling/frameworks (MLflow, Gradio, TensorBoard) | not required | CPU by default |
| `Data Science` | Data apps/labeling (Label Studio, Streamlit) | not required | CPU by default |

GPU is mandatory only where the workload requires it. An app that serves
its own inference engine (vLLM) must never spawn Ollama; an ML/DS tool
must not burn a GPU allocation on a session-local LLM it never uses.

**ABI compatibility:** user-space envs may be bind-mounted into the app
container, but must be ABI-compatible with the runtime that created them.
If a persistent env will run inside a container, create it inside that
same container image — never build it under an incompatible host
userspace and blindly mount it in.

Never mutate the compute-node OS: no `dnf`/`yum`/`apt`/`sudo` at runtime.

## Ollama-backed AI apps must wire Ollama into their service

Every app in the dashboard's **AI** subcategory (manifest
`subcategory: AI` / `Interactive Apps → AI`) — apps whose product IS
chat-model inference (Open WebUI, ChatOSS, Code Server AI Edition) —
must provision a session-local Ollama backend and point the app at it;
users should never have to configure a model server by hand.

This does NOT apply to the sibling subcategories in the table above:
`AI Infrastructure` apps are their own backends (vLLM must never launch
Ollama; Ray is generic compute), and `Machine Learning`/`Data Science`
apps do not consume a chat backend at all. Ollama wiring, GPU mandate,
and `num_gpu ≥ 1` apply only where the capability table requires them:

1. **Runtime** — the `/usr/local` host bind masks image-provided ollama
   installs; stage the shared runtime into the app dir first:
   `~/.local/share/ondemand/<app>/bin/ollama` → symlink to
   `/scratch/markov3/users/ollama-runtime/bin/ollama` (+ `lib/ollama`).
   See `chatoss/template/script.sh.erb` and `openwebui/template/script.sh.erb`.
2. **Per-session server** — allocate `OLLAMA_LOCAL_PORT` with
   `find_port` in `before.sh` (never hard-code 11434 — concurrent
   sessions collide), `ollama serve` on `127.0.0.1:$OLLAMA_LOCAL_PORT`,
   wait on `GET /api/version` with bounded retries, fail the session if
   it never becomes ready.
3. **GPU** — Ollama-backed AI apps submit to `markov_gpu` with
   `num_gpu ≥ 1`, `--nv`, and the NVIDIA lib/bin binds (see
   `openwebui/submit.yml.erb`). Other subcategories request GPU only
   where the workload needs it (vLLM yes; MLflow/Label Studio/
   Streamlit/Gradio/TensorBoard no; Ray optional).
4. **Models on scratch** — `OLLAMA_MODELS=/scratch/markov3/users/$USER/ollama/models`,
   pre-seeded once from the shared runtime's `models/` via `cp -asn`;
   pull missing models under `flock` on the model store (concurrent
   first launches share it); warm the selected model via `/api/generate`,
   non-fatally. `OLLAMA_KEEP_ALIVE=-1` keeps it resident.
5. **Wire the app** — write the app's config to the session URL before
   the UI starts (e.g. ChatOSS: `launch-ollama-host.json`,
   `chatoss.settings.v1.ollamaHost`, `custom-providers.json` for the
   OpenAI-compatible `/v1` endpoint). Re-seed every launch so dynamic
   ports stay correct.

### In-container shells need a real PS1

Singularity leaks `PS1="Singularity> "` into the container env; any
shell the app or user spawns shows a bare `Singularity>` prompt. Export a
real prompt early in `script.sh` (`export PS1='[\u@\h \W]\$ '`) so all
session children inherit it — see `chatoss/template/script.sh.erb`.

### Runtime installs must be idempotent

Do not blindly `pip install` on every launch. Keep a marker (version file,
checksum) under `~/.local/share/ondemand/<app>/`; install/update only when
the env is missing, the executable is absent, or the requested version
changed. Normal launches reuse the existing environment.

### No-FUSE rule

FUSE mounts are not permitted on Markov3 compute nodes — AppImages must be
extracted (`--appimage-extract`) and run from `squashfs-root/AppRun`, never
executed directly. (ChatOSS sidesteps this entirely: its RPM payload is
extracted with `rpm2cpio|cpio`, no FUSE involved.)

### Kiosk rule for single-app desktops

GUI apps whose tile is the whole product (matlab, mathematica, paraview,
relion, ansys_workbench, chatoss) run **kiosked**: `xfwm4` + `xfsettingsd`
only — **no `xfce4-panel`, `xfdesktop`, or `xfce4-session`** (panel menus,
desktop right-click, and the appfinder are escape vectors). A `wmctrl`
watchdog maximizes each real window once (≥400px wide, so dialogs stay
floating), and `xfce4-keyboard-shortcuts` custom bindings are cleared so
Alt+F2/terminal keys can't spawn other apps. The app runs under `wait` —
closing it ends the session.
