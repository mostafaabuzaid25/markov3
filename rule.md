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
- Desktop app in container: `chatoss/` (Ubuntu 24 image — newer glibc than RHEL 9)

## Dependency Resolution Rule

OOD apps must not install packages globally on Markov3 compute nodes.
When an app needs a runtime, library, compiler, Python package, CLI, or
supporting dependency, resolve it in this order:

1. **Existing environment module** — check `module spider` / `module avail`
   first; `module load` the version the app needs. Define the version once,
   don't hardcode it in multiple files.
2. **Mamba/Micromamba** — prefer a cluster-provided module; otherwise use
   `~/.local/bin/micromamba` into a persistent env at
   `~/.local/share/ondemand/<app>/env` (or `/scratch` when large).
3. **Python venv** — `python -m venv "$ENV_DIR"` when a suitable Python
   module/runtime exists and Conda isn't needed.
4. **pip inside that environment only** — `"$ENV_DIR/bin/python" -m pip
   install ...`. Never `sudo pip`, system Python, `/usr`, `/usr/local`,
   or `pip --user` for app-managed dependencies.
5. **Container image** — native/system libraries that can't come from the
   above (e.g. WebKitGTK, GTK, GLib for ChatOSS) belong in the app's SIF.

```
module → mamba/micromamba env → python venv → pip-in-env → container image
```

Never mutate the compute-node OS: no `dnf`/`yum`/`apt`/`sudo` at runtime.

### Runtime installs must be idempotent

Do not blindly `pip install` on every launch. Keep a marker (version file,
checksum) under `~/.local/share/ondemand/<app>/`; install/update only when
the env is missing, the executable is absent, or the requested version
changed. Normal launches reuse the existing environment.

### No-FUSE rule

FUSE mounts are not permitted on Markov3 compute nodes — AppImages must be
extracted (`--appimage-extract`) and run from `squashfs-root/AppRun`, never
executed directly. See `chatoss/template/script.sh.erb` for the pattern.

### Kiosk rule for single-app desktops

GUI apps whose tile is the whole product (matlab, mathematica, paraview,
relion, ansys_workbench, chatoss) run **kiosked**: `xfwm4` + `xfsettingsd`
only — **no `xfce4-panel`, `xfdesktop`, or `xfce4-session`** (panel menus,
desktop right-click, and the appfinder are escape vectors). A `wmctrl`
watchdog maximizes each real window once (≥400px wide, so dialogs stay
floating), and `xfce4-keyboard-shortcuts` custom bindings are cleared so
Alt+F2/terminal keys can't spawn other apps. The app runs under `wait` —
closing it ends the session.
