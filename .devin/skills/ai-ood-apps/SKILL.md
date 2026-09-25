% Creating a New OnDemand Interactive App on Markov3

This guide walks through creating a new Open OnDemand (OOD) Batch Connect interactive app using the same containerized approach as the existing COPS and Ollama apps.

By the end you will have a minimal, deployable app that:

- Starts a Slurm job on Markov3.
- Runs inside **its own dedicated SIF** —
  `/scratch/markov3/users/$USER/containers/sif/<app>.sif`. All container
  infrastructure lives on scratch under
  `$BUILD_ROOT=/scratch/markov3/users/$USER/containers` (the repo holds
  no container tree; home quota ~47 GiB can't host SIFs/workspaces):
  - def: `$BUILD_ROOT/definitions/<app>/<app>.def`
  - `%files` sources: `$BUILD_ROOT/sources/common/` (the `/opt/ood`
    layer) and `$BUILD_ROOT/sources/apps/<app>/` (`backend.sh` etc.)
  - Apache payload: `$BUILD_ROOT/payload/apache/root/`
  - workspace: `$BUILD_ROOT/build/<app>/`; logs: `$BUILD_ROOT/logs/`
  - deploys to `$BUILD_ROOT/sif/` via atomic `.tmp` rename
  Base images carry `build-local-inner.sh` + `post.sh` inside
  `definitions/<base>/` (extract → node-local chroot post → mksquashfs
  → `sif add/setprim` → deploy; see `$BUILD_ROOT/BUILD_REPORT.md`).
  Stage `sources/common/` into `build/<app>/common-src/` per build —
  node-local Lustre caches have served hours-stale copies into `%files`.
- Bakes every dependency at build time — **nothing is installed at
  session launch** (no pip/conda/npm/R/dnf, no env creation, no clones).
- Build workspaces stay on **scratch**; never SSH to nodes — monitor via
  `squeue`/`sacct`/logs under `$BUILD_ROOT/logs/`. Web images cannot
  `dnf` in `%post` (rpm payload unpack fails `cpio: ENOTTY` under
  `unshare -Ur` on Lustre) — they `%files`-inject the staged Apache tree
  (`$BUILD_ROOT/payload/apache/root`) and merge it in `%post`.
- For web apps, runs the standard chain
  `backend 127.0.0.1:$BACKEND_PORT → Apache TLS 127.0.0.1:$TLS_PORT →
  proxy.py 0.0.0.0:$OOD_PORT → OOD /rnode/` with a baked loading page
  gated on `$TMPDIR/markov3-ood/ready`.
- Keeps mutable user state under
  `/scratch/markov3/users/$USER/apps/<app>/` and ephemeral session
  state under `$TMPDIR/markov3-ood/` — never app envs on scratch, never
  runtime state in `$HOME/.local`.
- sqlite DBs (WAL mode especially) cannot live on scratch/NFS while in
  use — cross-host shm locks fail with `locking protocol`. Keep the live
  DB on `$TMPDIR`, seed from `$APP_STORE/data` at start, checkpoint back
  periodically with `VACUUM INTO` (see `chatoss/template/start-backend.sh`
  and rule.md "sqlite on NFS is forbidden for live DBs").
- Or launches a full desktop via NoVNC (VNC apps bake XFCE+kiosk and
  use `/opt/ood/bin/vnc-loading.sh` until the app window maps).

**Read `rule.md` first** — it is the architecture contract. The
per-pattern sections below still document OOD mechanics (forms, ERB,
`/rnode/`, VNC), but any guidance to install dependencies at launch or
to share `rhel9-xfce`/`datasci`/`rshiny` as a *runtime* is superseded
by the dedicated-SIF model.

---

## Three app patterns

| Pattern | Template | Use case | Example |
|---------|----------|----------|---------|
| **A. Proxy external service** | `basic` | Forward to existing HTTPS/HTTP backend | `cops` |
| **B. Run service in container** | `basic` | Run a web service (Open WebUI, Jupyter, etc.) directly | `ollama` |
| **C. Full desktop via NoVNC** | `vnc` | Launch XFCE/GNOME desktop with apps auto-started | `ollama_novnc`, `desktop` |

This guide covers all three patterns.

---

## 1. Choose a name and copy the COPS template

All development is done in:

```
/home/mxa1026/ondemand/dev/markov3
```

Pick a short, descriptive name. For this example we use `myapp`.

```sh
cd /home/mxa1026/ondemand/dev/markov3
cp -r cops myapp
cd myapp
```

Remove the git history of the copied directory and its own `.git` directory if it exists:

```sh
rm -rf .git
```

Then update or remove the app-specific files that came from COPS.

---

## 2. Minimal required files

A working OOD Batch Connect app needs at minimum:

```
myapp/
├── form.yml.erb
├── submit.yml.erb
├── manifest.yml
├── view.html.erb
├── info.html.erb        # optional, but useful
└── template/
    ├── before.sh.erb
    └── script.sh.erb
    └── proxy.py         # only if you need to proxy an external service
```

If your app runs its own HTTP/HTTPS service inside the container (like Open WebUI), `proxy.py` is not needed. If your app connects to an existing external service (like COPS), keep `proxy.py`.

---

## 3. Case A: Proxy an existing external service (like COPS)

This is the simplest case. The compute node starts a reverse proxy that forwards OnDemand requests to an existing HTTPS or HTTP backend.

### 3.1 `form.yml.erb`

Keep it minimal if the app should start immediately, or add user fields if needed.

```yaml
---
title: "My App"
cluster: "markov3"
description: "Stream the My App HTTPS service through the OnDemand reverse proxy."
submit: "submit.yml.erb"
```

### 3.2 `submit.yml.erb`

```erb
<%
  image = "/scratch/markov3/users/mxa1026/containers/sif/myapp.sif"
%>
---
script:
  queue_name: markov_cpu
  job_environment:
    SBATCH_EXPORT: "ALL"
  native:
    - "-c"
    - "7"
    - "--mem"
    - "8gb"
    - "--time=0-1"

batch_connect:
  template: "basic"
  script_wrapper: |
    cat << "CTRSCRIPT" > container.sh
    # # # # # # # # # # # # #
    #
    # START: RUNS IN CONTAINER
    #
    cd "$PWD"
    export PORT="${PORT}"
    export REMOTE_HOST="${REMOTE_HOST}"
    export REMOTE_PORT="${REMOTE_PORT}"

    %s
    #
    # END: RUNS IN CONTAINER
    #
    # # # # # # # # # # # # #
    CTRSCRIPT

    APPTAINER_BIND="$PWD,$HOME,/scratch,$TMPDIR"
    export APPTAINER_BIND

    /mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer exec <%= image %> /bin/bash container.sh
```

### 3.3 `template/before.sh.erb`

```sh
#!/usr/bin/env bash

export host=$(hostname)
export port=$(find_port "${host}")
export PORT="${port}"

export REMOTE_HOST="192.168.216.44"
export REMOTE_PORT="443"

chmod +x "${PWD}/script.sh" 2>/dev/null || true
```

### 3.4 `template/script.sh.erb`

```sh
#!/usr/bin/env bash

echo "$(date): Compute node $(hostname)"
echo "$(date): Starting proxy on port ${PORT} -> https://${REMOTE_HOST}:${REMOTE_PORT}"
python3 "$PWD/proxy.py"
```

### 3.5 `template/proxy.py`

Copy and adapt `cops/template/proxy.py`. It is a full Python HTTP/HTTPS reverse proxy using only the standard library.

The key behaviors it already provides:

- Listens on `0.0.0.0:$PORT` with `ThreadingHTTPServer`.
- Strips `/rnode/<host>/<port>/` or `/node/<host>/<port>/` from incoming paths.
- Rewrites the `Host` header to the upstream target.
- Connects to the upstream over HTTPS with TLS verification disabled.
- Supports WebSocket upgrade by handshaking with the upstream and relaying frames.

Change the default target if needed:

```python
REMOTE_HOST = os.environ.get("REMOTE_HOST", "your.service.ip")
REMOTE_PORT = int(os.environ.get("REMOTE_PORT", "443"))
```

### 3.6 `view.html.erb`

```erb
<a class="btn btn-primary" href="/rnode/<%= host %>/<%= port %>/">
  <i class="fa fa-eye"></i> Connect to My App
</a>
```

### 3.7 `manifest.yml`

```yaml
---
name: My App
category: Interactive Apps
role: batch_connect
description: |
  Stream the My App service through OnDemand.
icon: fa://desktop
```

Use any Font Awesome icon. CWRU-branded PNGs are also acceptable.

---

## 4. Case B: Run a new service inside the container (like Ollama)

If the app is the actual web service, the flow is the same except `script.sh.erb` starts the service and `proxy.py` is not needed.

### 4.1 `template/before.sh.erb`

```sh
#!/usr/bin/env bash

export host=$(hostname)
export port=$(find_port "${host}")
export PORT="${port}"

chmod +x "${PWD}/script.sh" 2>/dev/null || true
```

### 4.2 `template/script.sh.erb`

```sh
#!/usr/bin/env bash

echo "$(date): Compute node $(hostname)"
echo "$(date): Starting My Service on 0.0.0.0:${PORT}"

set -x
my-service --host 0.0.0.0 --port "$PORT"
```

Make sure `my-service` is in the container `PATH` or install it at runtime.

If the service only understands `127.0.0.1`, use `0.0.0.0` instead so the OOD reverse proxy can reach it.

---

## 4.5 Dependency Resolution Rule (mandatory)

**The container owns the application runtime and dependencies** — the
host only provides Slurm, Singularity, Lmod, binds, and GPU devices.
Never run `pip`/`npm`/`conda`/`mamba` against the OOD host. Deps live in
the image definition (`$BUILD_ROOT/definitions/<app>/<app>.def` on scratch,
`requirements.txt`/`package.json`/`environment.yml` — version-controlled)
or in the app's own persistent env created *inside* the container at
session start. Always name the manager explicitly:
`"$ENV/bin/python" -m pip install ...` (never bare `pip`), `npm`/`pnpm`
inside the container for Node apps. Each app has its own dependency
boundary — no shared site-packages/node_modules between apps.

Every new OOD app resolves dependencies in this order (authoritative copy:
`rule.md` → "Dependency Resolution Rule"):

1. **Existing module/runtime** — `module spider <pkg>`, `module avail`,
   `command -v <bin>`; `module load` what the app needs explicitly.
2. **Existing container dependency** — if the app's `.sif` already ships it
   (e.g. `rhel9-ollama.sif` → Ollama + `/opt/webui-venv`), use that copy;
   never reinstall per session.
3. **Micromamba/Mamba** — persistent env at
   `~/.local/share/ondemand/<app>/env`, created once under `flock` with a
   version marker, reused across sessions.
4. **Python venv + pip** — `python -m venv` under the app dir, then
   `"$ENV/bin/python" -m pip install` with pinned versions.
5. **Fail with a clear message** — no sixth fallback.

Prohibited at runtime: `sudo`/`su`, `dnf`/`yum`/`apt`/`rpm -i`, system
`pip`, `pip --user` as an uncontrolled fallback, writes to `/usr`,
`/usr/local`, `/lib64`, `/etc`, and any replacement of glibc/libstdc++.
Package installs happen only inside container image builds.

Envs that will run inside a container must be created **inside that same
container image** (ABI-compatible) — never build under the host userspace
and blindly mount it in.

### 4.6 Ollama-backed AI apps wire Ollama

Apps whose product IS chat-model inference (`subcategory: AI` —
Open WebUI, ChatOSS, Code Server AI) must provision a session-local
Ollama backend and point the app at it (full rule: `rule.md` →
"Ollama-backed AI apps must wire Ollama"). The sibling subcategories
differ: `AI Infrastructure` apps are their own backends (vLLM must NOT
launch Ollama), and `Machine Learning`/`Data Science` apps don't consume
a chat backend — GPU is mandatory only where the workload requires it.
Checklist for Ollama-backed apps:

- `markov_gpu` partition + `num_gpu ≥ 1` + `--nv` + NVIDIA lib/bin binds.
- `OLLAMA_LOCAL_PORT` from `find_port` in `before.sh` (never hard-code
  11434); `ollama serve` on `127.0.0.1:$OLLAMA_LOCAL_PORT`; bounded
  `/api/version` wait.
- Stage `/scratch/markov3/users/ollama-runtime` into the app's home dir
  (never bind broad `/usr/local` — it masks image-provided ollama and
  webui binaries under the image's own `/usr/local`; bind only the
  narrow paths needed, e.g. `/usr/local/ha/extbin` for firefox);
  `OLLAMA_MODELS` on `/scratch`; `flock`-guarded pull-if-missing;
  non-fatal `/api/generate` warm-up.
- Write the app's backend config to the session URL before the UI
  starts (ChatOSS pattern: `launch-ollama-host.json`,
  `custom-providers.json` for the `/v1` OpenAI endpoint, localStorage
  `chatoss.settings.v1.ollamaHost` via python3+sqlite3).
- Export `PS1='[\u@\h \W]\$ '` early in `script.sh` — otherwise
  in-app/in-desktop shells show the leaked `Singularity>` prompt.

## 5. User-configurable form fields

If you want the user to select cores, memory, time, etc., create a full `form.yml.erb` like `ollama/form.yml.erb`:

```yaml
---
title: "My App"
cluster: "markov3"
description: |
  Run My App on a Markov3 compute node.
attributes:
  bc_account:
    label: "Slurm Group"
    value: "arc_staff"
  type_partition:
    widget: select
    value: "markov_cpu"
    options:
      - [ "markov_cpu", "markov_cpu" ]
      - [ "markov_gpu", "markov_gpu" ]
  bc_num_hours:
    label: "Hours"
    widget: "number_field"
    value: 1
    min: 1
    max: 24
  num_cores:
    label: "CPU Cores"
    widget: "number_field"
    value: 2
    min: 1
    max: 128
  num_mem:
    label: "Memory (GB)"
    widget: "number_field"
    value: 8
    min: 1
    max: 256
form:
  - bc_account
  - type_partition
  - bc_num_hours
  - num_cores
  - num_mem
  - bc_email_on_started
submit: "submit.yml.erb"
```

Then reference the form values in `submit.yml.erb` with ERB:

```erb
  native:
    - "-c"
    - "<%= num_cores %>"
    - "--mem"
    - "<%= num_mem %>gb"
    - "--time=0-<%= bc_num_hours.to_i %>"
```

---

## 6. GPU support

For GPU jobs:

1. Add a `num_gpu` field to the form.
2. In `submit.yml.erb`, set `nv_flag = num_gpu.to_i > 0 ? "--nv" : ""` and pass `<%= nv_flag %>` to `apptainer exec`.
3. Request the GPU with `native: --gres=gpu:<%= num_gpu %>`.
4. Bind `/usr/local/software/cuda` and `/usr/local/software/cuda/lib64` if the app needs the host CUDA libraries.

See `ollama/submit.yml.erb` for the exact pattern.

---

## 7. Validating before submission

### 7.1 YAML skeleton

OOD renders `form.yml.erb` and `submit.yml.erb` through ERB. You can validate the rendered YAML locally with Python:

```sh
python3 -c "
import yaml, jinja2
# or run the ERB with ruby and pipe to python -m yaml
"
```

For a quick check, open the files and make sure:

- `---` appears at the top.
- `script_wrapper` is under `batch_connect:`, not under `script:`.
- Indentation is consistent (spaces, not tabs).

### 7.2 Check the generated files

Start a test session from the dashboard. Inspect:

```
~/ondemand/data/sys/dashboard/batch_connect/usr/mxa1026/myapp/output/<session_id>/
```

Files to read:

- `output.log` — main job output.
- `connection.yml` — `host` and `port` used by `view.html.erb`.
- `container.sh` — what was actually executed inside the container.
- `job_script_content.sh` — the host-side Slurm script.

---

## 8. Testing the session

1. Launch the app from the OnDemand `Interactive Apps` menu.
2. Wait for the session to be `Running`.
3. Click **Connect to My App**.
4. If you get `404 Not Found`, check:
   - The `host` value in `connection.yml` matches the OOD `host_regex`.
   - The `rnode_uri` and `node_uri` reverse proxy is enabled in `ood_portal.yml`.
5. If you get `Bad Gateway`, check `output.log` for proxy or service errors.

---

## 9. Deployment to the OOD dashboard

The dev tree is not automatically served by the OOD web node. An administrator must copy the app directory to the OOD web node's `sys/` app path.

```sh
# Example only — the admin will run this on the OOD web node
rsync -av /home/mxa1026/ondemand/dev/markov3/myapp /var/www/ood/apps/sys/
```

After deployment, the app appears in `Interactive Apps`. If it does not, the OOD dashboard may need a restart or the `my_app` directory may need correct permissions.

---

## 10. Git workflow

Commit and push your changes regularly:

```sh
git status
git diff
git add myapp
git commit -m "feat: add myapp OOD interactive app"
```

If `git pull` complains about unrelated histories (because the remote was initialized separately), merge with:

```sh
git pull origin main --allow-unrelated-histories
```

Resolve any conflicts, then commit the merge.

---

## 11. References

- Existing COPS proxy example: `cops/template/proxy.py`
- Existing service-inside-container example: `ollama/template/script.sh.erb`
- Existing desktop example: `desktop/` (reference only — `vnc` template has known issues on this cluster)
- `AGENTS.md` in this repo for cluster details, debugging, and historical notes.
- OnDemand docs: `https://osc.github.io/ood-documentation/latest/`

---

## 12. Case C: Full desktop via NoVNC (`vnc` template)

> **`port` is reserved in vnc apps.** OOD's vnc template runs
> `port=$((5900+display))` *before* sourcing `before.sh`, then launches
> `websockify <websocket> localhost:<port>`. A `before.sh` that does
> `export port=$(find_port …)` clobbers it — websockify then proxies
> the HTTP chain instead of the RFB server and noVNC hangs at
> "Connecting…" (verified live: chatoss proxied ws→OOD_PORT until the
> `export port=` line was removed). VNC apps must leave `port` alone;
> allocate `OOD_PORT`/`TLS_PORT`/`BACKEND_PORT` for any web chain.

This pattern uses OOD's built-in `vnc` template to launch a full graphical desktop (XFCE or GNOME) via NoVNC. The desktop session, TurboVNC (`vncserver`), and websockify all run **inside** the container on the compute node.

### 12.1 Key differences from `basic` template

- `batch_connect.template: "vnc"` (not `"basic"`)
- No `view.html.erb` needed — the `vnc` template generates the NoVNC connect button automatically.
- `script_wrapper` must export `PATH` to include `/opt/TurboVNC/bin` (baked into the image).
- The container runs a desktop session script (e.g., `xfce4-session`) instead of a single web service.
- `websockify_cmd: '/usr/bin/websockify'` — websockify is baked into the SIF.

### 12.2 `submit.yml.erb` (vnc pattern)

```erb
<%
  image = "/scratch/markov3/users/mxa1026/containers/sif/myapp.sif"
  nv_flag = num_gpu.to_i > 0 ? "--nv" : ""
%>
---
script:
  queue_name: <%= type_partition %>
  job_environment:
    SBATCH_EXPORT: "ALL"
  native:
    - "-c"
    - "<%= num_cores %>"
    - "--mem"
    - "<%= num_mem %>gb"
    - "--time=0-<%= bc_num_hours.to_i %>"
<% if num_gpu.to_i > 0 -%>
    - "--gres=gpu:<%= num_gpu %>"
<% end -%>

batch_connect:
  template: "vnc"
  websockify_cmd: '/usr/bin/websockify'
  script_wrapper: |
    cat << "CTRSCRIPT" > container.sh
    # # # # # # # # # # # # #
    #
    # START: RUNS IN CONTAINER
    #
    export PATH="$PATH:/usr/sbin:/opt/TurboVNC/bin"
    export XDG_RUNTIME_DIR=$TMPDIR
    export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:/opt/libjpeg-turbo/lib64"

    unset APPTAINER_BIND
    mkdir -p $TMPDIR/.singularity/cache
    export APPTAINER_CACHEDIR=$TMPDIR/.singularity/cache

    echo "slurm:x:975" >> /etc/group
    echo "slurm:x:975:975::/etc/slurm:/bin/false" >> /etc/passwd

    export NUM_GPU="<%= num_gpu %>"

    %s
    #
    # END: RUNS IN CONTAINER
    #
    # # # # # # # # # # # # #
    CTRSCRIPT

    # Never bind /usr/local broadly (rule.md) — TurboVNC, websockify,
    # xfwm4 and the app all live in the image.
    APPTAINER_BIND="$HOME,/run,/scratch,/mnt/vstor,/var/lib/sss/pipes/,/etc/pam.d/system-auth,$TMPDIR,$TMPDIR/log:/var/log"
    tr -d '-' < /proc/sys/kernel/random/uuid > "$PWD/machine-id"
    APPTAINER_BIND="$APPTAINER_BIND,$PWD/machine-id:/etc/machine-id"
    SLURM_DIRS="/etc/slurm,/var/run/munge,/usr/lib64/slurm"
    SLURM_COMMANDS="/usr/bin/squeue,/usr/bin/sbatch,/usr/bin/sinfo,/usr/bin/sacct,/usr/bin/sdiag,/usr/bin/sprio,/usr/bin/scontrol"
    SLURM_LIBS=`find /usr/lib64/ -type f -name "libreadline*" -or -name "libhistory*" -or -name "libtinfo*" -or -name "libmunge*" | tr '\n' ','`
    APPTAINER_BIND="$APPTAINER_BIND,$SLURM_DIRS,$SLURM_COMMANDS,$SLURM_LIBS"

    <% if Integer(num_gpu) > 0 %>
    NVIDIA_DRIVERS=`find  /usr/lib64/ -type f -name "libnv*" -or -name "libcuda*" | tr '\n' ','`
    NVIDIA_COMMANDS=`find /usr/bin/ -type f -name "nvidia*" | tr '\n' ','`
    APPTAINER_BIND="$APPTAINER_BIND,$NVIDIA_DRIVERS,$NVIDIA_COMMANDS"
    <% end %>

    export APPTAINER_BIND
    mkdir -p $TMPDIR/log

    /mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer exec <%= nv_flag %> <%= image %> /bin/bash container.sh
```

### 12.3 `template/before.sh.erb`

```sh
#!/usr/bin/env bash

host_ip=$(hostname -I 2>/dev/null | awk '{print $1}')
host_fqdn=$(hostname -f 2>/dev/null)
if [[ -n "$host_fqdn" && "$host_fqdn" != *.* ]]; then
    domain=$(dnsdomainname 2>/dev/null || hostname -d 2>/dev/null)
    [ -n "$domain" ] && host_fqdn="${host_fqdn}.${domain}"
fi
[[ -n "$host_fqdn" && "$host_fqdn" == *.* ]] || host_fqdn=""
host_short=$(hostname)
export host="${host_ip:-${host_fqdn:-$host_short}}"

# `port` is RESERVED by the vnc template — OOD sets port=5900+display
# (the Xvnc RFB port) BEFORE sourcing before.sh and websockify proxies
# to localhost:$port. Never `export port=` here — noVNC will stall at
# "Connecting…" while websockify proxies the wrong target. If the app
# also needs the web chain, allocate OOD_PORT/TLS_PORT/BACKEND_PORT:
export OOD_PORT=$(find_port "${host}")
export TLS_PORT=$(find_port "${host}")
export BACKEND_PORT=$(find_port "${host}")
while [ "$TLS_PORT" = "$OOD_PORT" ]; do TLS_PORT=$(find_port "${host}"); done
while [ "$BACKEND_PORT" = "$OOD_PORT" ] || [ "$BACKEND_PORT" = "$TLS_PORT" ]; do BACKEND_PORT=$(find_port "${host}"); done

chmod +x "${PWD}/script.sh" 2>/dev/null || true
```

### 12.4 `template/script.sh.erb` (auto-launch app in desktop)

```sh
#!/usr/bin/env bash

PYENV_DIR="$HOME/.local/share/ondemand/ollama-webui/env"
DATA_DIR="$HOME/.local/share/ondemand/ollama-webui/data"
CACHE_DIR="$HOME/.cache/pip"

mkdir -p "$DATA_DIR" "$CACHE_DIR"
export PATH="$PYENV_DIR/bin:$PATH"
export DATA_DIR
export PIP_CACHE_DIR="$CACHE_DIR"
export OLLAMA_BASE_URL="http://${OLLAMA_HOST:-127.0.0.1}:${OLLAMA_PORT:-11434}"
export OLLAMA_BASE_URLS="[\"$OLLAMA_BASE_URL\"]"

if [ "${NUM_GPU:-0}" -gt 0 ]; then
    "$PYENV_DIR/bin/pip" install --no-warn-script-location --no-cache-dir cuda-toolkit[all] ... || true
fi

"$PYENV_DIR/bin/pip" install --no-warn-script-location open-webui ollama

# Start Open WebUI in background
export DATA_DIR
open-webui serve --host 0.0.0.0 --port "$PORT" &
WEBUI_PID=$!

# Wait for readiness
for i in {1..60}; do
    curl -sSf "http://127.0.0.1:${PORT}/" >/dev/null 2>&1 && break
    sleep 2
done

# Launch Firefox (from host bind) in kiosk mode to Open WebUI
firefox --kiosk "http://localhost:${PORT}" &

# Hold session (VNC template manages desktop lifecycle)
wait $WEBUI_PID
```

### 12.5 Notes on the `vnc` template

- The OOD `vnc` template starts Xvfb + TurboVNC + websockify on the host compute node *before* running the container.
- The container script (sourced at `%s`) runs inside the container and should start the desktop session (e.g., `xfce4-session`).
- In `desktop`, the container script sources a desktop-specific script (e.g., `rhel9-xfce.sh`) which runs `xfce4-session`.
- For `ollama_novnc`, the container script directly installs Open WebUI, starts it, and launches Firefox. The desktop session is managed by the VNC template's Xvfb + TurboVNC stack.
- Firefox is provided via `/usr/local/ha/extbin` bind mount (host has Firefox in that location).
- No `view.html.erb` is needed — the OOD dashboard shows a "Connect to Desktop" button automatically for `vnc` template apps.