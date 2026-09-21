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

## Reference implementations

- Proxy app: `cops/submit.yml.erb`
- Service-in-container: `openwebui`, `codeserver`
- VNC desktop: `openwebui/submit.yml.erb` (`template: "vnc"`)
- Desktop app in container: `chatoss/` (`rhel9-ollama.sif` — Open WebUI + Ollama serving `juliusai/chatoss`)

## Dependency Resolution Rule

OOD apps must not install packages globally on Markov3 compute nodes.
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
3. **Micromamba/Mamba** — persistent user-owned env at
   `~/.local/share/ondemand/<app>/env` (or `/scratch` when large),
   created once under `flock` with a version marker, reused between
   sessions. Pinned Python (3.11 where the existing apps prove it).
   Never touch the user's base conda or write init into
   `~/.bashrc`/`~/.bash_profile`/`~/.profile`.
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

**ABI compatibility:** user-space envs may be bind-mounted into the app
container, but must be ABI-compatible with the runtime that created them.
If a persistent env will run inside a container, create it inside that
same container image — never build it under an incompatible host
userspace and blindly mount it in.

Never mutate the compute-node OS: no `dnf`/`yum`/`apt`/`sudo` at runtime.

### Runtime installs must be idempotent

Do not blindly `pip install` on every launch. Keep a marker (version file,
checksum) under `~/.local/share/ondemand/<app>/`; install/update only when
the env is missing, the executable is absent, or the requested version
changed. Normal launches reuse the existing environment.

### No-FUSE rule

FUSE mounts are not permitted on Markov3 compute nodes — AppImages must be
extracted (`--appimage-extract`) and run from `squashfs-root/AppRun`, never
executed directly. Prefer containerized/service-based packaging over
AppImages entirely (the `chatoss` desktop AppImage was abandoned for the
Ollama model + Open WebUI service architecture).

### Kiosk rule for single-app desktops

GUI apps whose tile is the whole product (matlab, mathematica, paraview,
relion, ansys_workbench, chatoss) run **kiosked**: `xfwm4` + `xfsettingsd`
only — **no `xfce4-panel`, `xfdesktop`, or `xfce4-session`** (panel menus,
desktop right-click, and the appfinder are escape vectors). A `wmctrl`
watchdog maximizes each real window once (≥400px wide, so dialogs stay
floating), and `xfce4-keyboard-shortcuts` custom bindings are cleared so
Alt+F2/terminal keys can't spawn other apps. The app runs under `wait` —
closing it ends the session.
