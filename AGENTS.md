# Open OnDemand Apps on Markov3 — Developer & Handover Documentation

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

All OOD interactive apps on Markov use Singularity/Apptainer. The interactive service itself runs inside the container; the compute node only needs Slurm and the Singularity runtime. **This is a hard rule — see `rule.md`.** No app service runs directly on the host.

### 2.1 Container images and definitions

- Definition files: `/usr/local/ha/def/`
- Built images: `/usr/local/ha/containers/`
- Image used by COPS, Ollama, and the reference apps: `rhel9-xfce.sif`

To rebuild a container:

```sh
sbatch /usr/local/ha/def/xfce/build.sh
```

When the build finishes the new `.sif` is placed in `/usr/local/ha/containers/`. Running jobs keep using the image they started with; users must start a new session to pick up a rebuilt image.

### 2.2 How `batch_connect` launches the container

`submit.yml.erb` defines the `script_wrapper` that runs on the compute node *before* the container starts. The wrapper:

1. Writes a `container.sh` script into the session directory (`$PWD`).
2. Sets `SINGULARITY_BIND` so the session directory is visible inside the container.
3. Runs `singularity run <%= image %> /bin/bash container.sh`.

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

## 4. COPS App — `mxa1026_cops`

Location: `/home/mxa1026/ondemand/dev/markov3/mxa1026_cops`

### 4.1 What it does

COPS is an existing HTTPS web service running at `192.168.216.44:443`. The OOD app launches a small Slurm job on Markov, starts a Python reverse proxy inside the `rhel9-xfce` container, and exposes the service through the OOD `/rnode/` reverse proxy.

### 4.2 File responsibilities

- `form.yml.erb` — minimal form; no user-configurable fields. The form is hidden from the user and submits immediately.
- `submit.yml.erb` — Slurm request and `batch_connect script_wrapper` that launches the Singularity container.
- `template/before.sh.erb` — sets `host`, `port`, `PORT`, `REMOTE_HOST`, `REMOTE_PORT`, and makes `script.sh` executable.
- `template/script.sh.erb` — runs `python3 "$PWD/proxy.py"` inside the container.
- `template/proxy.py` — the reverse proxy.
- `view.html.erb` — connect button linking to `/rnode/<%= host %>/<%= port %>/`.
- `manifest.yml` — OOD app metadata.
- `info.html.erb` — optional info shown while the job is starting.

### 4.3 `before.sh.erb`

```sh
export host=$(hostname)
export port=$(find_port "${host}")
export PORT="${port}"
export REMOTE_HOST="192.168.216.44"
export REMOTE_PORT="443"
chmod +x "${PWD}/script.sh" 2>/dev/null || true
```

`find_port` is provided by OOD's batch connect base script and chooses an unused port on the compute node.

### 4.4 `script.sh.erb`

```sh
echo "$(date): Compute node $(hostname)"
echo "$(date): Starting Python TLS proxy on port ${PORT} -> https://${REMOTE_HOST:-192.168.216.44}:${REMOTE_PORT:-443}"
python3 "$PWD/proxy.py"
```

### 4.5 `template/proxy.py`

A standard-library Python HTTP/HTTPS reverse proxy. It:

- Binds to `0.0.0.0:$PORT` using `http.server.ThreadingHTTPServer`.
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
cp /home/mxa1026/ondemand/dev/markov3/mxa1026_cops/template/proxy.py /tmp/cops_proxy_test/proxy.py
cd /tmp/cops_proxy_test
REMOTE_HOST=192.168.216.44 REMOTE_PORT=443 PORT=12345 \
  /usr/local/software/singularity/4.3.1/bin/singularity exec \
  /usr/local/ha/containers/rhel9-xfce.sif python3 proxy.py &
sleep 3
curl -sS -o /dev/null -w "%{http_code}\n" http://127.0.0.1:12345/
```

A `200` response means the proxy reached COPS successfully.

---

## 5. Ollama / Open WebUI App — `mxa1026_ollama`

Location: `/home/mxa1026/ondemand/dev/markov3/mxa1026_ollama`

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
    /usr/local/software/singularity/4.3.1/bin/singularity run <%= nv_flag %> <%= image %> /bin/bash container.sh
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

## 6. VSCodium + Ollama App — `mxa1026_vscodium`

Location: `/home/mxa1026/ondemand/dev/markov3/mxa1026_vscodium`

### 6.1 What it does

Browser-based VSCodium IDE (`codium-server`, the reh-web build) running **inside `rhel9-ollama.sif`** via the standard `script_wrapper` — see `rule.md` (container-first is mandatory for all apps). A per-session Ollama backend on a dynamic port powers the preinstalled Continue extension. The UX mirrors `mxa1026_codeserver`: one click, token-cookie auth, `working_dir` opens directly.

### 6.2 How it differs from `mxa1026_codeserver`

| | code-server app | vscodium app |
|---|---|---|
| Runtime | `code-server` on the host | everything inside `rhel9-ollama.sif` |
| Server | `code-server` on `0.0.0.0:$port` | `codium-server` on `127.0.0.1:$UPSTREAM_PORT` + `proxy.py` on `0.0.0.0:$port` (both in-container; shared netns) |
| Auth | `--auth=password` + `key` cookie + POST `/login` | `--connection-token` + `?tkn=` / `vscode-tkn` cookie |
| Working dir | positional arg | `--default-folder` + `?folder=` in connect URL |
| conn_params | `code_server_version` | `token`, `working_dir` |

### 6.3 Why `proxy.py` is still needed

This portal has **only `/rnode/`** (`/node/` 404s). `/rnode/` strips the prefix before forwarding, but `codium-server` is a base-path-aware backend — it is launched with `--server-base-path /rnode/<host>/<port>` so every absolute URL it emits already carries the prefix. `proxy.py` listens on the `connection.yml` port, re-adds `$BASE_PATH` to each stripped request path, and forwards to `127.0.0.1:$UPSTREAM_PORT` over plain HTTP. It also relays WebSocket upgrades (required — the workbench's remote extension host connects over WS through the same base path).

Verified locally: `?tkn=` → `302` + `Set-Cookie: vscode-tkn=<token>` → workbench HTML, static assets (19MB workbench.js) stream correctly, `vscode-tkn` cookie alone authenticates, bad/missing token → 403.

### 6.4 Runtimes on scratch

- `codium-server`: `/scratch/markov3/users/vscodium-runtime/vscodium-web/bin/codium-server` (reh-web tarball; self-heals via curl if missing). The **desktop** VSCodium tarball (`vscodium-runtime/codium`, Electron) is a different artifact used by the deployed `usr/` VNC variant — do not confuse them.
- `ollama`: inside the container the image's `/usr/local/bin/ollama` + `/usr/local/lib/ollama` are used directly (`/usr/local` is NOT bound). `/scratch/markov3/users/ollama-runtime/{bin,lib}` is the extracted copy for any host-side/fallback use.
- **Shared model seed:** `/scratch/markov3/users/ollama-runtime/models` — the image's `/opt/ollama/models` copied out (26G: llama3.1:8b, mistral:7b, qwen2.5:14b, phi4:14b, nomic-embed-text). `script.sh` `cp -asn`-seeds each user's `/scratch/markov3/users/$USER/ollama/models` every launch (instant, idempotent); it also deletes dangling symlinks first so stores whose links point at a removed seed path self-heal.
- Continue VSIX: `/scratch/markov3/users/vscodium-web-ext/Continue.continue-2.1.0/extension` → symlinked into `$VSC_DATA/extensions`; `~/.continue/config.yaml` is rewritten each launch with the session's `OLLAMA_LOCAL_PORT`.

### 6.5 Notes

- `working_dir` is resolved in `before.sh.erb` (dir exists → itself, file → dirname, else `$HOME`) and exported as a conn_param so `view.html.erb` can add `?folder=` to the connect URL.
- GPU: `--nv` + the NVIDIA lib/bin binds are added when `num_gpu > 0`; `ollama serve` inside the container then sees the GPU.
- `ollama serve` needs `lib/ollama` next to `bin/ollama` — keep the `runtime/{bin,lib}` layout for the scratch fallback.
- **Webview fix (Continue GUI):** this VSCodium build's `product.json` ships a `webviewContentExternalBaseUrlTemplate` pointing at a stale Microsoft CDN commit (`ef65ac1…`), so every extension webview iframe loaded a blank shim → Continue's panel stuck "loading". `script.sh` patches `workbench.html` at session start: a small inline script sets `webviewEndpoint` (in the `vscode-workbench-web-configuration` options JSON) to our own static route `{{WORKBENCH_WEB_BASE_URL}}/out/vs/workbench/contrib/webview/browser/pre` — scheme/host/port/commit all auto-derived. Webview *content* never hits the network: the service-worker shim resolves `*.vscode-resource.vscode-cdn.net` sentinel URLs via postMessage through the remote extension host. The patch is idempotent (skips if `webviewEndpoint` already present) and re-applies if the runtime is restaged.

### 6.6 Sibling app — `mxa1026_codeserver` (code-server + Ollama + Continue)

Same Ollama+Continue stack on **code-server 4.96.2** instead of codium-server. code-server serves relative URLs so `/rnode/` works natively — **no proxy.py, no webview patch** (its workbench already uses same-origin webviews, which is why Continue's GUI works there out of the box).

- `submit.yml.erb`: `basic` template + the **mxa1026_ollama-style** `script_wrapper` — same bind list `$HOME,/run,/usr/local,/scratch,/mnt/vstor,/var/lib/sss/pipes,/etc/pam.d/system-auth,$TMPDIR,$TMPDIR/log:/var/log`. The `/usr/local` bind brings `/usr/local/software/code-server` (and host tools) but masks the image's ollama, so `script.sh` stages it via the home symlink trick (`$HOME/.local/share/ondemand/ollama-webui/{bin,lib}` → `/scratch/markov3/users/ollama-runtime`), exactly like `mxa1026_ollama`. The image has **no git**, so `/usr/bin/git` + `/usr/libexec/git-core` are bound too (needed for Source Control; same in `mxa1026_vscodium`).
- `before.sh.erb`: `port`/`PORT` for code-server + `OLLAMA_LOCAL_PORT` with a collision re-draw loop.
- `script.sh.erb`: `unset VSCODE_IPC_HOOK_CLI` (a leaked value makes code-server act as a CLI client and exit), Ollama model seed, `~/.continue/config.yaml` per session port, Continue VSIX linked into `$CODE_SERVER_DATAROOT/extensions` **only if no `continue.continue-*` exists** (a gallery-installed 2.0.0 is left untouched), then `exec code-server --auth=password --bind-addr=0.0.0.0:$port`.
- Auth unchanged: `view.html.erb` sets the `key` cookie + POSTs `password` to `/rnode/<h>/<p>/login`.

Verified in-container: ollama 0.34.0 on the session port, code-server login → cookie → workbench → `?folder=` redirect, all 200/302.

---

## 7. Creating a New Containerized OOD App

Use `mxa1026_cops` or `mxa1026_ollama` as a template. The minimal files are:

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

## 8. Deployment

The dev tree is at `/home/mxa1026/ondemand/dev/markov3`. OOD does **not** automatically pick up apps from this directory on the dev node. An administrator must sync them to the OOD web node's app directory (commonly `/var/www/ood/apps/sys/` or the equivalent for this site).

Until an admin deploys, only the developer may see the app, or it may not be visible at all. If the dashboard does not reflect recent changes after an admin deploys, OOD may cache app metadata; a new interactive session is usually enough to pick up new `template/` files.

---

## 9. Debugging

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
| Page loads but is not interactive | WebSocket not proxied | Add WebSocket upgrade handling (see `mxa1026_cops/template/proxy.py`) |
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

## 10. Historical Notes and Decisions

- **COPS target changed from `192.168.216.44:443` to `cops.priv.cwru.edu` and back.** `cops.priv.cwru.edu` resolves to the same IP inside the cluster but is not resolvable from all clients. The IP is kept as the upstream target to avoid DNS issues.
- **COPS proxy evolution:** started as a raw TCP-to-TLS tunnel, became an HTTP/HTTPS reverse proxy, gained WebSocket support, briefly gained response-body URL rewriting for the iDRAC console, then was reverted to the simpler reverse-proxy behavior because response rewriting was fragile and the iDRAC DNS issue is client-side.
- **Ollama environment:** created once and persisted to avoid reinstalling PyTorch/CUDA on every session. The `PYENV_DIR` is bind-mounted into the container.

---

## 11. References

- OnDemand `rnode`/`node` reverse proxy docs: `https://osc.github.io/ood-documentation/latest/how-tos/app-development/interactive/view.html`
- OnDemand batch connect template variables: `https://osc.github.io/ood-documentation/latest/how-tos/app-development/interactive/template.html`
- Singularity/Apptainer bind docs: `https://apptainer.org/docs/user/latest/bind_paths_and_mounts.html`
- Open WebUI docs: `https://docs.openwebui.com/`
- Ollama Python library: `https://github.com/ollama/ollama-python`
