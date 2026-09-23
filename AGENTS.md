# Open OnDemand Apps on Markov3 — Developer & Handover Documentation

> Architecture diagrams for the AI apps (request path, session anatomy,
> Continue↔Ollama wiring, pattern decision tree, failure map):
> [ARCHITECTURE.md](ARCHITECTURE.md). Container-first rule: [rule.md](rule.md).

> **Session-start required skill:**
> [`cops-change-verification`](.agents/skills/cops-change-verification/SKILL.md)
> — every COPS change must prove software-wide wiring (consumers traced,
> UI verified in a real browser, persistence round-tripped, stale refs
> audited, cross-module regression run) before it may be called
> complete. Short form: module green ≠ COPS green. Full text:
> `rule.md` → "COPS Software-Wide Change Verification".

This document describes the containerized OnDemand interactive applications being built for the Markov3 cluster, with detailed notes on the COPS and Ollama/Open WebUI apps, the reverse proxy, common failure modes, and how to extend the work.

---

## 1. Environment and Cluster

- **Cluster:** `markov3`
- **Slurm account used by the apps:** `arc_staff`
- **Default COPS partition/resources (fixed):**
  - `queue_name: markov_cpu`
  - `-c 7`
  - `--mem 8gb`
  - `--time=0-1`
- **Singularity/Apptainer:** `/usr/local/software/singularity/4.3.1/bin/singularity`
- **Container image used by the apps:** `/usr/local/ha/containers/rhel9-xfce.sif`
- **User development area for OOD apps:** `/home/mxa1026/ondemand/dev/markov3`
- **Admin deployment path:** `/var/www/ood/apps/sys/` does not exist on the dev node. An administrator must copy the app directories to the OOD web node's `sys/` directory for them to appear in the dashboard.
- **Micromamba:** installed at `~/.local/bin/micromamba`.
- **Persistent Ollama/WebUI Python environment:** `~/.local/share/ondemand/ollama-webui/env` (Python 3.11, created from `conda-forge`).

---

## 2. Container Approach for Batch Connect Apps

> **Current architecture (dedicated per-app SIFs — see `rule.md` for the
> full contract):** every app runs its own dedicated
> `/scratch/markov3/users/$USER/containers/sif/<app>.sif`, built from
> `$BUILD_ROOT/definitions/<app>/<app>.def` where
> `$BUILD_ROOT=/scratch/markov3/users/$USER/containers`. All container
> infrastructure lives on scratch — `definitions/`, `sources/` (common
> layer + per-app `%files` payloads), `payload/apache/`, `build/`
> workspaces, `logs/`, `sif/` (deployed runtime images). The repo holds
> no container tree (home quota ~47 GiB). The SIF bakes the entire
> app runtime — binaries, Python/R/Node envs, Apache+mod_ssl, the
> `/opt/ood` common layer (proxy.py, start-web.sh, supervise.sh, loading
> page, cert gen, markov-hostinfo, bashrc) and `/opt/app/start-backend.sh`.
>
> **No dependency installation at session launch** — no pip/conda/npm/R
> installs, no env creation, no git clone in `script.sh`. If it's needed
> it goes in the `.def` `%post`/`%files`.
>
> Runtime data placement:
> - `/scratch/markov3/users/$USER/apps/<app>/` — mutable user state only
>   (database, artifacts, models, workspace, uploads). No envs on scratch.
> - `$TMPDIR/markov3-ood/` — ephemeral session state (Apache pid/logs,
>   per-session self-signed TLS cert, `ready` marker, sockets, configs).
>
> Web apps use a 3-port chain allocated in `before.sh.erb`:
> `browser → OOD /rnode/ → proxy.py 0.0.0.0:$OOD_PORT → Apache TLS
> 127.0.0.1:$TLS_PORT → backend 127.0.0.1:$BACKEND_PORT`. Apache serves a
> baked loading page until `$TMPDIR/markov3-ood/ready` exists; the page
> polls `/__ood_ready` and auto-transitions. `script.sh.erb` is a thin
> wrapper exporting `APP_NAME`/`APP_STORE`/`APP_HEALTH_URL`/`APP_BACKEND_CMD`
> then `exec /opt/ood/bin/start-web.sh`.
>
> The shared base images (`datasci`, `rshiny`, `imaging`, `rhel9-xfce`,
> `bc_jupyter`, `spark`, `codeserver`, `paraview`, `pluto`,
> `rhel9-ollama`, `rhel9-gnome`) are now **build bases only** — never
> runtime targets. Sections below describing shared-image runtimes and
> scratch envs are historical until each app finishes migration.

All OOD interactive apps on Markov use Singularity/Apptainer. The interactive service itself runs inside the container; the compute node only needs Slurm and the Singularity runtime. **This is a hard rule — see `rule.md`.** No app service runs directly on the host.

### 2.0 Per-user state: scratch, not $HOME

Persistent app state (cache, config, data) lives on scratch, never NFS home.
The uniform pattern in `template/script.sh.erb`:

```sh
APP_HOME="$HOME/.local/share/ondemand/<app>"            # stable legacy path
APP_STORE="/scratch/markov3/users/${USER}/<app>"       # real data location
# ... one-time migrate + symlink $APP_HOME -> $APP_STORE ...
export XDG_CACHE_HOME="$APP_STORE/xdg-cache"
export XDG_CONFIG_HOME="$APP_STORE/xdg-config"
export XDG_DATA_HOME="$APP_STORE/xdg-data"
```

`/scratch/markov3/users` is mode 1777 — users' dirs are auto-created.
Shared read-mostly runtimes also live there: `ollama-runtime`,
`relion-runtime`, `cellprofiler-runtime`, `chimerax-runtime`, `fiji-runtime`,
`vscodium-web-ext`. VNC/desktop apps instead use `mktemp`/session-staged
XDG dirs (ephemeral by design). Exceptions that stay in `$HOME`: `~/.vnc`
(TurboVNC hard-requires it) and `notebook_dir`/`cd $HOME` (user files).

### 2.1 Container images and definitions

- Definition files: `/usr/local/ha/def/` (admin-owned prod) and
  `$BUILD_ROOT/definitions/<app>/` on scratch (dev)
- Built images: `/usr/local/ha/containers/` (prod) and
  `$BUILD_ROOT/sif/` (dev — what `submit.yml.erb` references)
- Image used by COPS, Ollama, and the reference apps: `rhel9-xfce.sif`
- `relion.sif` (rockylinux:9 + conda/libmamba `bioconda::relion` → `/opt/relion`):
  built from `definitions/relion/` on scratch. The env is also mirrored
  to `/scratch/markov3/users/relion-runtime` and bound at `/opt/relion`
  inside the `relion` VNC app — the GUI entry is `relion_schemegui <scheme>`
  (bioconda ships no `relion` maingui binary); scheme templates live at
  `/opt/relion/share/relion/Schemes/{prep,proc,amyprep,amyproc}` (copied from
  the upstream 5.1.0 tag — the package omits them).
- `rhel9-ollama.sif` — code-server, Open WebUI, TensorBoard (Ollama + Python 3.11 + Firefox)
- `ubuntu24-xfce.sif`/`fedora42-xfce.sif` — ChatOSS and other apps needing newer glibc than RHEL 9

To rebuild a container:

```sh
sbatch /usr/local/ha/def/xfce/build.sh
```

When the build finishes the new `.sif` is placed in `/usr/local/ha/containers/`. Running jobs keep using the image they started with; users must start a new session to pick up a rebuilt image.

### 2.2 How `batch_connect` launches the container

`submit.yml.erb` defines the `script_wrapper` that runs on the compute node *before* the container starts. The wrapper:

1. Writes a `container.sh` script into the session directory (`$PWD`).
2. Sets `SINGULARITY_BIND` so the session directory is visible inside the container.
3. Runs `apptainer exec <%= image %> /bin/bash container.sh` (`exec`, not
   `run` — the SIF runscript wraps args in `/bin/bash`, producing
   `/bin/bash /bin/bash …` → ENOEXEC "cannot execute binary file").

The OOD-rendered `before.sh` and `script.sh` are inserted where `%s` appears in `container.sh`, so they execute *inside* the container.

Critical rule:

> `script_wrapper` must be under `batch_connect:` in `submit.yml.erb`. If it is accidentally placed under `script:`, OOD ignores it and tries to run `script.sh` directly, which will fail because the target binaries are inside the container.

### 2.3 File permissions inside the container

`script.sh` must be executable. Set the mode on disk **and** re-run `chmod +x` in `before.sh` before it is invoked:

```sh
chmod +x "${PWD}/script.sh" 2>/dev/null || true
```

---

## 3. Open OnDemand Reverse Proxy (`rnode` / `node`)

OOD provides two reverse-proxy URL patterns:

- `/node/<host>/<port>/...` — forwards the **full** request path to the backend. Use this when the backend can be configured to serve under a base URL.
- `/rnode/<host>/<port>/...` — strips `/rnode/<host>/<port>` from the path before forwarding. Use this when the backend uses relative paths and does not know it is behind a proxy.

Both patterns must be enabled by an administrator in `/etc/ood/config/ood_portal.yml` with a `host_regex` that matches the `<host>` portion. The `host_regex` must be chosen carefully; if it does not match the value written to `connection.yml`, OOD returns `404 Not Found` before ever contacting the compute node.

For these apps, `view.html.erb` uses `/rnode/<%= host %>/<%= port %>/`.

### 3.1 Hostname / IP issues

The value of `host` in `connection.yml` is used in the `/rnode/` URL. Short hostnames (e.g., `classc022t`) may not be resolvable from the OOD web node, and FQDNs (e.g., from `hostname -f`) have been unreliable on the compute nodes, sometimes returning the short name. Therefore:

- **COPS** currently uses the short hostname (`export host=$(hostname)`).
- **Ollama** currently prefers the first non-loopback IP (`hostname -I | awk '{print $1}'`) and falls back to FQDN or short hostname.

The best value depends on the cluster's `host_regex`. If the OOD web node can resolve IP addresses or short names, use whichever matches. If `host_regex` requires a domain suffix, an FQDN is needed and may require the admin to adjust the regex.

---

## 4. COPS App — `cops`

Location: `/home/mxa1026/ondemand/dev/markov3/cops`

### 4.1 What it does

COPS is an existing HTTPS web service running at `192.168.216.44:443`. The OOD app runs the **standard 3-port chain** in its own `cops.sif`: the *backend* is the baked Python reverse proxy (`/opt/app/cops-proxy.py`) bound to `127.0.0.1:$BACKEND_PORT` forwarding to the remote service; the common layer adds Apache TLS + the OOD-facing proxy + loading gate in front.

### 4.2 File responsibilities

- `form.yml.erb` — minimal form; no user-configurable fields. The form is hidden from the user and submits immediately.
- `submit.yml.erb` — Slurm request and `batch_connect script_wrapper` that launches `cops.sif`.
- `template/before.sh.erb` — standard 3-port allocation (`OOD_PORT`/`TLS_PORT`/`BACKEND_PORT`, `port=$OOD_PORT`) plus `REMOTE_HOST`/`REMOTE_PORT` for the backend.
- `template/script.sh.erb` — standard web script: `exec /opt/ood/bin/start-web.sh` with `APP_NAME=cops`.
- `template/proxy.py` — the reverse proxy, baked at `/opt/app/cops-proxy.py`; honors `BIND_HOST` (backend sets `127.0.0.1`).
- `view.html.erb` — connect button linking to `/rnode/<%= host %>/<%= port %>/`.
- `manifest.yml` — OOD app metadata.
- `info.html.erb` — optional info shown while the job is starting.

### 4.3 `before.sh.erb`

```sh
export host=$(hostname)
export OOD_PORT=$(find_port "${host}")
export TLS_PORT=$(find_port "${host}" ${OOD_PORT})
export BACKEND_PORT=$(find_port "${host}" ${OOD_PORT} ${TLS_PORT})
export port="${OOD_PORT}"
export REMOTE_HOST="192.168.216.44"
export REMOTE_PORT="443"
chmod +x "${PWD}/script.sh" 2>/dev/null || true
```

`find_port` is provided by OOD's batch connect base script and chooses an unused port on the compute node.

### 4.4 `script.sh.erb`

```sh
export APP_NAME="cops"
export APP_STORE="/scratch/markov3/users/${USER}/apps/cops"
export APP_BACKEND_CMD="/opt/app/start-backend.sh"
exec /opt/ood/bin/start-web.sh
```

### 4.5 `template/proxy.py`

A standard-library Python HTTP/HTTPS reverse proxy. It:

- Binds to `$BIND_HOST:$PORT` using `http.server.ThreadingHTTPServer` (`BIND_HOST` defaults `0.0.0.0`; the baked backend sets `127.0.0.1` since Apache TLS sits in front).
- Strips `/rnode/<host>/<port>/` or `/node/<host>/<port>/` from incoming request paths.
- Rewrites the `Host` header to the upstream COPS host (`192.168.216.44:443`).
- Uses an unverified TLS context (`check_hostname=False, verify_mode=CERT_NONE`) because the COPS service uses an internal/self-signed certificate.
- Forwards `GET`, `HEAD`, `POST`, `PUT`, `PATCH`, `DELETE`, and `OPTIONS`.
- Handles WebSocket upgrades by performing the TLS handshake with the upstream and then doing a raw socket relay.
- Streams response bodies.
- Keeps `log_message` disabled to avoid flooding `output.log`.

Proxy target defaults:

```python
REMOTE_HOST = os.environ.get("REMOTE_HOST", "192.168.216.44")
REMOTE_PORT = int(os.environ.get("REMOTE_PORT", "443"))
BIND_HOST = os.environ.get("BIND_HOST", "0.0.0.0")   # backend sets 127.0.0.1
```

### 4.6 COPS known issues and lessons

1. **Path stripping** — OOD `rnode` is supposed to strip the prefix, but the proxy also strips it defensively.
2. **Host header** — The upstream COPS service needs `Host: 192.168.216.44` (or the configured `REMOTE_HOST`). If the `Host` header from the browser is forwarded unchanged, the upstream may reject or misroute the request.
3. **WebSocket** — COPS (Shiny-based) uses WebSocket for live updates. The proxy performs the upgrade handshake manually; without this the page loads static assets but is not interactive.
4. **Response body URL rewriting** — The COPS/iDRAC interface contains absolute URLs to `cops.priv.cwru.edu` and `192.168.216.44`. Rewriting those in HTML/JS responses was attempted but was fragile and was removed in favor of the simpler "normal" reverse proxy. If the embedded iDRAC console cannot resolve `cops.priv.cwru.edu` from the browser, that is a DNS/client-side issue and cannot be fixed by the compute-node proxy.
5. **DNS** — `cops.priv.cwru.edu` resolves to `192.168.216.44` inside the cluster (`getent hosts cops.priv.cwru.edu`). The COPS service is reached via the IP; the `Host` header is set to the IP. If a future deployment requires `Host: cops.priv.cwru.edu`, set `REMOTE_HOST="cops.priv.cwru.edu"` and ensure the container can resolve it (already true via cluster DNS) and the browser can resolve it (not guaranteed outside the cluster).

### 4.7 Testing the COPS proxy locally

From the dev/login node:

```sh
mkdir -p /tmp/cops_proxy_test
cp /home/mxa1026/ondemand/dev/markov3/cops/template/proxy.py /tmp/cops_proxy_test/proxy.py
cd /tmp/cops_proxy_test
REMOTE_HOST=192.168.216.44 REMOTE_PORT=443 PORT=12345 \
  /usr/local/software/singularity/4.3.1/bin/singularity exec \
  /usr/local/ha/containers/rhel9-xfce.sif python3 proxy.py &
sleep 3
curl -sS -o /dev/null -w "%{http_code}\n" http://127.0.0.1:12345/
```

A `200` response means the proxy reached COPS successfully.

---

## 5. Ollama / Open WebUI App — `openwebui`

Location: `/home/mxa1026/ondemand/dev/markov3/openwebui`

### 5.1 What it does

Launches Open WebUI inside the `rhel9-xfce` Singularity container. It keeps a normal OOD submission form and installs `open-webui` and `ollama` with `pip` at runtime into a persistent Python 3.11 micromamba environment.

### 5.2 File responsibilities

- `form.yml.erb` — normal form: account, partition, hours, cores, memory, GPUs, Ollama host/port, email.
- `submit.yml.erb` — Slurm request and `script_wrapper` that binds the persistent env/data/cache and optionally adds `--nv` for GPU jobs.
- `template/before.sh.erb` — selects `host` (IP preferred), `port`, creates the persistent Python 3.11 environment if missing.
- `template/script.sh.erb` — installs/updates `open-webui` and `ollama` with pip, optionally installs CUDA pip packages when `NUM_GPU > 0`, and runs `open-webui serve`.
- `view.html.erb` — connect button linking to `/rnode/<%= host %>/<%= port %>/`.

### 5.3 `before.sh.erb` (key logic)

```sh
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

### 5.4 `submit.yml.erb` (GPU handling)

```erb
<%
  image = "/usr/local/ha/containers/rhel9-xfce.sif"
  nv_flag = num_gpu.to_i > 0 ? "--nv" : ""
%>
...
batch_connect:
  template: "basic"
  conn_params:
    - host
    - port
  script_wrapper: |
    ...
    SINGULARITY_BIND="$PWD,$HOME/.local/share/ondemand/ollama-webui,$HOME/.cache/pip:$HOME/.cache/pip"
    if [ -d "/usr/local/software/cuda" ]; then
      SINGULARITY_BIND="${SINGULARITY_BIND},/usr/local/software/cuda:/usr/local/software/cuda"
    fi
    if [ -d "/usr/local/software/cuda/lib64" ]; then
      SINGULARITY_BIND="${SINGULARITY_BIND},/usr/local/software/cuda/lib64:/usr/local/software/cuda/lib64"
    fi
    /mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer exec <%= nv_flag %> <%= image %> /bin/bash container.sh
```

`-c`, `--mem`, `--time`, and `--gres=gpu:<num>` come from the form values.

### 5.5 `script.sh.erb` (runtime install)

```sh
PYENV_DIR="$HOME/.local/share/ondemand/ollama-webui/env"
DATA_DIR="$HOME/.local/share/ondemand/ollama-webui/data"
CACHE_DIR="$HOME/.cache/pip"

export PATH="$PYENV_DIR/bin:$PATH"
export DATA_DIR
export PIP_CACHE_DIR="$CACHE_DIR"
export OLLAMA_BASE_URL="http://${OLLAMA_HOST:-127.0.0.1}:${OLLAMA_PORT:-11434}"
export OLLAMA_BASE_URLS="[\"$OLLAMA_BASE_URL\"]"

if [ "${NUM_GPU:-0}" -gt 0 ]; then
    "$PYENV_DIR/bin/pip" install --no-warn-script-location --no-cache-dir cuda-toolkit[all] ...
fi

"$PYENV_DIR/bin/pip" install --no-warn-script-location open-webui ollama

open-webui serve --host 0.0.0.0 --port "$PORT"
```

The first launch downloads a large dependency tree (PyTorch, Transformers, NVIDIA packages, etc.), so it can take several minutes. Subsequent launches reuse the persistent environment and are much faster.

### 5.6 Ollama / Open WebUI known issues

1. **No cluster module for `ollama` or `open-webui`** — the app installs them with pip at runtime.
2. **Python 3.11 required** — Open WebUI does not run on the system Python 3.9. The micromamba env provides 3.11.
3. **Host/IP** — The app uses the compute node's first non-loopback IP for the `rnode` URL because short hostnames and FQDNs have been unreliable.
4. **GPU support** — `--nv` is added when GPUs are requested, `/usr/local/software/cuda` is bind-mounted, and CUDA Python packages are installed inside the container. The host driver/device files are exposed by `--nv`.
5. **Open WebUI base URL** — Open WebUI is served at the root (`/`) on the local port. OOD `rnode` strips the prefix, so `open-webui serve --host 0.0.0.0 --port "$PORT"` is sufficient.

---

## 6. code-server + Ollama App — `codeserver`

Location: `/home/mxa1026/ondemand/dev/markov3/codeserver`

Browser-based VS Code IDE (code-server 4.96.2) running **inside `rhel9-ollama.sif`** via the standard `script_wrapper` — see `rule.md` (container-first is mandatory for all apps). A per-session Ollama backend on a dynamic loopback port powers the **Cline** extension through `api_proxy.py` — an authenticated OpenAI-compatible endpoint on `OLLAMA_API_PORT` where the API key is the OOD session UUID. code-server serves relative URLs so `/rnode/` works natively — **no proxy.py for the IDE, no webview patch** (its workbench already uses same-origin webviews).

- `submit.yml.erb`: `basic` template + the **ollama-style** `script_wrapper` — same bind list `$HOME,/run,/usr/local,/scratch,/mnt/vstor,/var/lib/sss/pipes,/etc/pam.d/system-auth,$TMPDIR,$TMPDIR/log:/var/log`. The `/usr/local` bind brings `/usr/local/software/code-server` (and host tools) but masks the image's ollama, so `script.sh` stages it via the home symlink trick (`$HOME/.local/share/ondemand/ollama-webui/{bin,lib}` → `/scratch/markov3/users/ollama-runtime`), exactly like `ollama`. The image has **no git**, so `/usr/bin/git` + `/usr/libexec/git-core` are bound too (needed for Source Control).
- `before.sh.erb`: `port`/`PORT` for code-server + `OLLAMA_LOCAL_PORT` with a collision re-draw loop.
- `script.sh.erb`: `unset VSCODE_IPC_HOOK_CLI` (a leaked value makes code-server act as a CLI client and exit), Ollama model seed, `api_proxy.py` launched on `OLLAMA_API_PORT` (Bearer = session UUID → Ollama loopback), `~/.cline/data/{globalState,secrets}.json` merged each launch with the session's provider/baseUrl/model/key (Cline 4.x stores config as plain JSON — merge, never clobber task history), `OLLAMA_KEEP_ALIVE=-1` so the model stays resident in VRAM, then `exec code-server --auth=password --bind-addr=0.0.0.0:$port`.
- Cline is user-installed from the gallery (`saoudrizwan.claude-dev` 4.x). `script.sh` symlinks a staged copy from `/scratch/markov3/users/vscodium-web-ext/` only when **no** `saoudrizwan.claude-dev-*` dir exists — a real install always wins. Continue is purged at launch (`continue.continue-*`, `~/.continue`).
- `SINGULARITYENV_SESSION_STAGED_DIR` passes the session dir into the container (`$PWD` inside is `$HOME`, not the session dir).
- Auth unchanged: `view.html.erb` sets the `key` cookie + POSTs `password` to `/rnode/<h>/<p>/login`.
- `working_dir` form field opens the selected directory; `num_mem` defaults to 16 GB (idle stack ~4 GB before any model; an early 4 GB job OOM-killed the extension host while loading an 8.5 GB model).

Verified in-container: ollama 0.34.0 on the session port, code-server login → cookie → workbench → `?folder=` redirect, all 200/302.

---

## 7. ChatOSS Desktop App — `chatoss`

Location: `/home/mxa1026/ondemand/dev/markov3/chatoss`

ChatOSS (Tauri/WebKitGTK desktop AI chat client) as an OOD **VNC desktop** app — `template: "vnc"`, kiosk-style: the app is the foreground process, maximized; closing it ends the session.

- **Image:** `/usr/local/ha/containers/fedora42-xfce.sif`, built from `containers/fedora42-xfce/fedora42-xfce.def` via `sbatch containers/fedora42-xfce/build.slurm`. **Fedora, not RHEL 9** — the ChatOSS RPM links `libwebkit2gtk-4.1.so.0`/`libsoup-3.0.so.0`, and RHEL 9's repos (AppStream/BaseOS/CRB/EPEL, verified) carry only the older `webkit2gtk3` 4.0 API. Fedora 42 ships `webkit2gtk4.1` natively. The image is a minimal kiosk XFCE stack (`xfwm4`/`xfsettingsd`/`xfconf`/`xfdesktop`/`wmctrl`, no panel) + TurboVNC/websockify + the checksum-verified RPM baked in. Builds use scratch workspaces (site policy — no node-local TMPDIR builds, no SSH debugging). Note: `rpm`/`dnf` *transaction* payload unpack fails `cpio: ENOTTY` under `unshare -Ur` on Lustre — use `rpm2cpio | cpio` payload extraction or a staged file tree instead.
- **RPM, not AppImage:** pinned artifact `ChatOSS-1.26.5-1.x86_64.rpm` (SHA-256 `1950ce80…a472d`). Its binary needs only **GLIBC_2.34, no GLIBCXX** — RHEL 9-native; it links the *system* `libwebkit2gtk-4.1.so.0`/`libgtk-3.so.0`. The earlier `GLIBC_2.35`/`GLIBCXX_3.4.30` failures came from the AppImage's *bundled Ubuntu* libs. **Never** patch host glibc/libstdc++ or use `LD_LIBRARY_PATH` hacks.
- **Payload extraction, not install:** `rpm2cpio | cpio`, checksum-verified — into the image at build time (`/usr/bin/chat-oss`), or per-user as fallback. No rpm db, no root, no host changes.
- **Per-user fallback / version-override:** `~/.local/share/ondemand/chatoss/` (symlink → `/scratch/markov3/users/$USER/chatoss`; $HOME quota is small). Layout: `versions/<v>/root/` (payload + `.complete`), `current` symlink, `cache/` (RPM), `data|config/` (XDG), `env/`, `state/`, `logs/`. Resolution: image `chat-oss` → extracted `versions/<v>/root` → download+sha256+extract under `flock` (atomic `.tmp`→rename). Bump `CHATOSS_VERSION`/`CHATOSS_SHA256` in `script.sh.erb` to roll out a release.
- **ABI gate:** `script.sh` runs `ldd` on the discovered binary plus an `objdump` GLIBC/GLIBCXX check against the container's real versions; unresolved deps fail with the missing libs/symbols listed — no silent image fallback.
- **Persistence:** Tauri honours `XDG_*` → `chatoss/{data,config,cache}`; pre-existing `~/.local/share/com.chatoss.desktop` data migrates in once.
- **Session-local Ollama backend (GPU):** the app runs on `markov_gpu` only (`num_gpu ≥ 1`, `--nv` + NVIDIA binds). `before.sh` allocates `OLLAMA_LOCAL_PORT`; `script.sh` stages the shared `/scratch/…/ollama-runtime` binary into `chatoss/bin` (the `/usr/local` bind masks image copies), runs `ollama serve` on `127.0.0.1:$OLLAMA_LOCAL_PORT` with a bounded `/api/version` wait, then `flock`-pulls the form-selected `juliusai/chatoss:<tag>` into `OLLAMA_MODELS` (`/scratch/…/ollama/models`, pre-seeded once from the runtime's `models/`), and warms it via `/api/generate` (non-fatal). `OLLAMA_KEEP_ALIVE=-1`; `kill $OLLAMA_PID` on EXIT. The app may also try to spawn/kill `ollama` itself (its launch server manages the backend) — a watchdog inside the launcher re-runs `ollama serve` whenever `http://$OLLAMA_HOST/api/version` stops answering, so the endpoint stays alive whether our serve or the app's spawn owns the port.
- **Pre-seeded app config (no sign-in gate):** before the desktop starts, `script.sh` writes `ChatOSS/launch-ollama-host.json` + `launch-default-model.json`, seeds `ChatOSS/custom-providers.json` with the session's OpenAI-compatible endpoint (`…/v1`), and upserts WebKit localStorage keys `chatoss.settings.v1` (merging — only `ollamaHost` is overwritten) and `chatoss.model.v1` via `python3`+sqlite3 (UTF-16-LE `ItemTable`). The app therefore boots with Ollama already configured — the "Get started" cloud-signup gate is bypassed.
- **Startup:** `before.sh` fixes a symlinked `~/.vnc`; `script.sh` exports a real `PS1` early (Singularity leaks `Singularity> ` into the env — without this, ChatOSS's built-in terminal shows that prompt), logs diagnostics, writes a launcher (`WEBKIT_DISABLE_DMABUF_RENDERER=1` + `LIBGL_ALWAYS_SOFTWARE=1` — WebKitGTK's DMABUF path crashes under VNC and probes the NVIDIA card on GPU nodes → blank webview; software GL fixes it while Ollama still uses CUDA); `desktops/fedora-xfce.sh` runs xfwm4+xfsettingsd only (no panel/desktop/session = kiosk), locks xfwm4 down (borderless_maximize, empty button_layout, `/xfwm4/custom` shortcuts cleared → no close/minimize buttons, no Alt+F4/Alt+space/show-desktop), a `wmctrl` watchdog re-maximizes the app window every pass, `exec` waits on it.
- **GPU partition** by default; form follows the standard pattern (2 h, 7 cores, 8 GB, `markov_gpu`, 1 GPU) + a `chatoss_model` select (latest/0.5b/1.1b/20b).
- Dependency resolution for new apps follows the hierarchy in `rule.md`.

---

## 8. Creating a New Containerized OOD App

Use `cops` or `openwebui` as a template. The minimal files are:

```
my_app/
├── form.yml.erb
├── submit.yml.erb
├── manifest.yml
├── view.html.erb
└── template/
    ├── before.sh.erb
    └── script.sh.erb
```

Checklist:

1. `form.yml.erb` — define the form widgets and reference `submit.yml.erb`.
2. `submit.yml.erb` — set Slurm resources and the `batch_connect script_wrapper` that runs Singularity. Use `SINGULARITY_BIND` to expose the session directory and any persistent data directories.
3. `template/before.sh.erb` — export `host`, `port`/`PORT`, and any app-specific environment. Use `chmod +x` on `script.sh`.
4. `template/script.sh.erb` — start the actual service inside the container. Make sure the binary is in the container's `PATH`.
5. `view.html.erb` — link to `/rnode/<%= host %>/<%= port %>/`.
6. `manifest.yml` — give the app a title, category, and icon.
7. Validate skeleton YAML with Python or `yamllint` before testing.
8. Ask an admin to copy the directory into the OOD web node's `sys/` app path.

---

## 10. Deployment

The dev tree is at `/home/mxa1026/ondemand/dev/markov3`. OOD does **not** automatically pick up apps from this directory on the dev node. An administrator must sync them to the OOD web node's app directory (commonly `/var/www/ood/apps/sys/` or the equivalent for this site).

Until an admin deploys, only the developer may see the app, or it may not be visible at all. If the dashboard does not reflect recent changes after an admin deploys, OOD may cache app metadata; a new interactive session is usually enough to pick up new `template/` files.

---

## 11. Debugging

### 9.1 Session output directory

Every interactive session writes to:

```
~/ondemand/data/sys/dashboard/batch_connect/usr/mxa1026/<app_name>/output/<session_id>/
```

Key files:

- `output.log` — stdout/stderr from `script.sh` and the service.
- `connection.yml` — `host`, `port`, and `password` used by `view.html.erb`.
- `container.sh` — the wrapper actually executed inside the container.
- `job_script_content.sh` — the host-side script generated by OOD.
- `script.sh` — the rendered `template/script.sh.erb`.
- `proxy.py` / other copied assets — the rendered `template/` files.

### 9.2 Common errors

| Symptom | Likely cause | Fix |
|--------|---------------|-----|
| `script.sh: Permission denied` | `script.sh` is not executable | `chmod +x template/script.sh.erb` and `chmod +x "${PWD}/script.sh"` in `before.sh.erb` |
| `404 Not Found` from `/rnode/...` | `host` in `connection.yml` does not match OOD `host_regex`, or `rnode_uri` is not enabled | Check `connection.yml` and ask the admin to verify `ood_portal.yml` |
| `Bad Gateway` or connection refused | The proxy/service has crashed or the port is not listening | Read `output.log`; test the port on the compute node |
| Page loads but is not interactive | WebSocket not proxied | Add WebSocket upgrade handling (see `cops/template/proxy.py`) |
| `ModuleNotFoundError: 'open_webui'` | The pip install is still running or failed | Wait for `pip install` to finish; check `pip_install.log` in the session directory |
| CORS / mixed-content errors | Open WebUI or COPS makes absolute requests to a different origin | The backend must be configured or the proxy must rewrite absolute URLs |
| Slow asset loading | Single-threaded proxy or per-request TLS handshakes | Use `ThreadingHTTPServer` and keep `log_message` quiet |

### 9.3 Live tests

From the login node you can usually reach the compute node by its short name or IP if the cluster network allows it. Test the service directly:

```sh
# Inside the container on the compute node (or via ssh)
curl -k -sS -o /dev/null -w "%{http_code}\n" https://192.168.216.44:443/
```

Test the local proxy from the compute node:

```sh
curl -sS -o /dev/null -w "%{http_code}\n" http://127.0.0.1:$PORT/
```

---

## 12. Historical Notes and Decisions

- **COPS target changed from `192.168.216.44:443` to `cops.priv.cwru.edu` and back.** `cops.priv.cwru.edu` resolves to the same IP inside the cluster but is not resolvable from all clients. The IP is kept as the upstream target to avoid DNS issues.
- **COPS proxy evolution:** started as a raw TCP-to-TLS tunnel, became an HTTP/HTTPS reverse proxy, gained WebSocket support, briefly gained response-body URL rewriting for the iDRAC console, then was reverted to the simpler reverse-proxy behavior because response rewriting was fragile and the iDRAC DNS issue is client-side.
- **Ollama environment:** created once and persisted to avoid reinstalling PyTorch/CUDA on every session. The `PYENV_DIR` is bind-mounted into the container.

---

## 13. References

- OnDemand `rnode`/`node` reverse proxy docs: `https://osc.github.io/ood-documentation/latest/how-tos/app-development/interactive/view.html`
- OnDemand batch connect template variables: `https://osc.github.io/ood-documentation/latest/how-tos/app-development/interactive/template.html`
- Singularity/Apptainer bind docs: `https://apptainer.org/docs/user/latest/bind_paths_and_mounts.html`
- Open WebUI docs: `https://docs.openwebui.com/`
- Ollama Python library: `https://github.com/ollama/ollama-python`
