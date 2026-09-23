# Creating a New OnDemand Interactive App on Markov3

This guide walks through creating a new Open OnDemand (OOD) Batch Connect interactive app using the same containerized approach as the existing COPS and Ollama apps.

By the end you will have a minimal, deployable app that:

- Starts a Slurm job on Markov3.
- Runs inside **its own dedicated SIF**
  (`/scratch/markov3/users/$USER/containers/sif/<app>.sif`) built from
  `$BUILD_ROOT/definitions/<app>/<app>.def` on scratch — the SIF is the
  entire application runtime. All container infrastructure lives under
  `$BUILD_ROOT=/scratch/markov3/users/$USER/containers` (the repo holds
  none; home quota ~47 GiB). See `rule.md` → Builds for the layout and
  the extract→chroot→mksquashfs→`sif setprim` pipeline.
- Installs **nothing** at session launch — every dependency is baked
  at build time (`%post`/`%files`). No pip/conda/npm/R/dnf at runtime.
- For web apps runs the standard chain
  `backend 127.0.0.1:$BACKEND_PORT → Apache TLS 127.0.0.1:$TLS_PORT →
  proxy.py 0.0.0.0:$OOD_PORT → OOD /rnode/` behind a baked loading
  page; `script.sh.erb` just exports `APP_*` vars and execs
  `/opt/ood/bin/start-web.sh`.
- Stores user state under `/scratch/markov3/users/$USER/apps/<app>/`
  and ephemeral session state under `$TMPDIR/markov3-ood/`.

**Read `rule.md` first** — it is the binding architecture contract.
The guide below still covers OOD mechanics (forms, ERB templates,
`/rnode/` vs `/node/`, VNC), but wherever it suggests installing
dependencies at launch or using a shared base SIF as the *runtime*,
the dedicated-SIF model supersedes it.

---

## Three app patterns

| Pattern | Template | Use case | Example |
|---------|----------|----------|---------|
| **A. Proxy external service** | `basic` | Forward to existing HTTPS/HTTP backend | `cops` |
| **B. Run service in container** | `basic` | Run a web service (Open WebUI, Jupyter, etc.) directly | `openwebui` |
| **C. Full desktop via NoVNC** | `vnc` | Launch XFCE/GNOME desktop with apps auto-started | `openwebui`, `desktop`, `chatoss` |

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

    SINGULARITY_BIND="$PWD"
    export SINGULARITY_BIND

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

## 5. User-configurable form fields

If you want the user to select cores, memory, time, etc., create a full `form.yml.erb` like `openwebui/form.yml.erb`:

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

See `openwebui/submit.yml.erb` for the exact pattern.

---

## 6.5 Dependencies — resolution order (mandatory)

**The container owns the application's runtime and dependencies; the host
only launches it.** Never run `pip`/`npm`/`conda`/`mamba` against the OOD
host. Deps are declared in version-controlled files and live either in the
image (`$BUILD_ROOT/definitions/<app>/<app>.def` on scratch + `requirements.txt`/`package.json`/
`environment.yml`) or in the app's own persistent env created *inside* the
container. Always name the manager explicitly —
`"$ENV/bin/python" -m pip install ...`, never bare `pip`; `npm`/`pnpm`
inside the container for Node apps. One dependency boundary per app —
no shared `site-packages`/`node_modules` between apps.

When your app needs a runtime, library, or CLI, resolve in this order
(full policy in `rule.md`):

1. **Existing module/runtime** — `module spider <pkg>`, `command -v <bin>`;
   `module load` the needed version.
2. **Container-provided dependency** — if the app's `.sif` already ships it
   (e.g. `rhel9-ollama.sif` → Ollama + `/opt/webui-venv`), use that copy.
3. **Micromamba/Mamba** — persistent env at `~/.local/share/ondemand/<app>/env`
   (use `/scratch` for large trees — `$HOME` quota is small).
4. **Python venv + pip** — `python -m venv`, then `"$ENV/bin/pip"`.
   Never `sudo pip` / system Python / `/usr` / `/usr/local` / `pip --user`.
5. **Fail clearly** — there is no OS-modification fallback. Package installs
   belong to container image builds only.

Installs must be **idempotent**: keep a marker under
`~/.local/share/ondemand/<app>/` and reinstall only when the env is missing,
the executable is absent, or the version changed; guard first-launch races
with `flock` — see `chatoss/template/script.sh.erb` (versioned
`versions/<v>/root/` payload + `.complete` marker + flock-guarded
sha256-verified extraction) and `openwebui/`.

**No FUSE:** AppImages must be extracted (`--appimage-extract`) and run via
`squashfs-root/AppRun` — never mounted. RPM payloads likewise extract with
`rpm2cpio | cpio`, not `rpm -i`. See `chatoss/`.

For a **desktop GUI app** (not a web service), use pattern C (`vnc`) and
copy `chatoss/`: a fixed-image submit wrapper, kiosk `xfwm4`-only desktop
with a `wmctrl` maximize watchdog, and the app as the foreground process.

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
- Existing service-inside-container example: `openwebui/template/script.sh.erb`
- Existing desktop example: `desktop/` (reference only — `vnc` template has known issues on this cluster)
- `AGENTS.md` in this repo for cluster details, debugging, and historical notes.
- OnDemand docs: `https://osc.github.io/ood-documentation/latest/`

---

## 12. Case C: Full desktop via NoVNC (`vnc` template)

> **Warning:** The OOD `vnc` template was attempted on this cluster and failed with `Failed to connect to server`. The TurboVNC/Xvfb/websockify stack is not properly configured on the compute nodes. Use `desktop` as a reference for the pattern, but be aware it may not work without OOD admin changes to the portal and compute-node VNC configuration.

This pattern uses OOD's built-in `vnc` template to launch a full graphical desktop (XFCE or GNOME) via NoVNC. The desktop runs inside the Singularity container, while Xvfb, TurboVNC, and websockify run on the host compute node.

### 12.1 Key differences from `basic` template

- `batch_connect.template: "vnc"` (not `"basic"`)
- No `view.html.erb` needed — the `vnc` template generates the NoVNC connect button automatically.
- `script_wrapper` must export `PATH` to include `/opt/TurboVNC/bin:/usr/local/ha/extbin` (host bind mounts).
- The container runs a desktop session script (e.g., `xfce4-session`) instead of a single web service.
- Host paths like `/usr/local`, `/opt/TurboVNC`, `/usr/local/ha/extbin` are bind-mounted to provide VNC server, Xvfb, and browsers (Firefox).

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
    export PATH="$PATH:/opt/TurboVNC/bin:/usr/local/ha/extbin"
    export XDG_RUNTIME_DIR=$TMPDIR
    export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:/opt/libjpeg-turbo/lib64"

    unset SINGULARITY_BIND
    mkdir -p $TMPDIR/.singularity/cache
    export SINGULARITY_CACHEDIR=$TMPDIR/.singularity/cache

    echo "slurm:x:975" >> /etc/group
    echo "slurm:x:975:975::/etc/slurm:/bin/false" >> /etc/passwd

    cd "$PWD"
    export PORT="${PORT}"
    export OLLAMA_HOST="<%= ollama_host %>"
    export OLLAMA_PORT="<%= ollama_port %>"
    export NUM_GPU="<%= num_gpu %>"

    %s
    #
    # END: RUNS IN CONTAINER
    #
    # # # # # # # # # # # # #
    CTRSCRIPT

    SINGULARITY_BIND="$HOME,/run,/usr/local,/scratch,/mnt/vstor,/var/lib/sss/pipes/,/etc/pam.d/system-auth,$TMPDIR,$TMPDIR/log:/var/log"
    SLURM_DIRS="/etc/slurm,/var/run/munge,/usr/lib64/slurm"
    SLURM_COMMANDS="/usr/bin/squeue,/usr/bin/sbatch,/usr/bin/sinfo,/usr/bin/sacct,/usr/bin/sdiag,/usr/bin/sprio,/usr/bin/scontrol"
    SLURM_LIBS=`find /usr/lib64/ -type f -name "libreadline*" -or -name "libhistory*" -or -name "libtinfo*" -or -name "libmunge*" | tr '\n' ','`
    SINGULARITY_BIND="$SINGULARITY_BIND,$SLURM_DIRS,$SLURM_COMMANDS,$SLURM_LIBS"

    <% if Integer(num_gpu) > 0 %>
    NVIDIA_DRIVERS=`find  /usr/lib64/ -type f -name "libnv*" -or -name "libcuda*" | tr '\n' ','`
    NVIDIA_COMMANDS=`find /usr/bin/ -type f -name "nvidia*" | tr '\n' ','`
    SINGULARITY_BIND="$SINGULARITY_BIND,$NVIDIA_DRIVERS,$NVIDIA_COMMANDS"
    <% end %>

    SINGULARITY_BIND="$SINGULARITY_BIND,$HOME/.local/share/ondemand/ollama-webui,$HOME/.cache/pip:$HOME/.cache/pip"
    if [ -d "/usr/local/software/cuda" ]; then
      SINGULARITY_BIND="${SINGULARITY_BIND},/usr/local/software/cuda:/usr/local/software/cuda"
    fi
    if [ -d "/usr/local/software/cuda/lib64" ]; then
      SINGULARITY_BIND="${SINGULARITY_BIND},/usr/local/software/cuda/lib64:/usr/local/software/cuda/lib64"
    fi

    export SINGULARITY_BIND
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

export port=$(find_port "${host}")
export PORT="${port}"

PYENV_DIR="$HOME/.local/share/ondemand/ollama-webui/env"
if [[ ! -d "$PYENV_DIR/bin" ]]; then
    mkdir -p "$HOME/.local/share/ondemand/ollama-webui"
    "$HOME/.local/bin/micromamba" create -y -p "$PYENV_DIR" python=3.11 pip setuptools -c conda-forge
fi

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
