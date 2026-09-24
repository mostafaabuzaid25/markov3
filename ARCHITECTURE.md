% AI OOD Apps on Markov3 — Architecture

How the AI/LLM interactive apps (`codeserver`, `openwebui`,
`chatoss`) are built: the request path, the session anatomy,
the Continue↔Ollama wiring, and the failure modes that shaped it.

Hard rule for all of it: see [rule.md](rule.md) — services run **inside**
the Singularity container, always.

---

##  Request path — browser to compute node

New (dedicated-SIF) chain for every web app — `codeserver.sif`,
`openwebui.sif`, `chatoss.sif`, `mlflow.sif`, …:

```mermaid
flowchart LR
    subgraph Browser
        B[Browser tab]
    end

    subgraph Portal["OOD web node"]
        P["/rnode/&lt;host&gt;/&lt;OOD_PORT&gt;/…<br/>(strips prefix, forwards)"]
    end

    subgraph Node["Compute node (Slurm job)"]
        subgraph Ctr["<app>.sif — dedicated immutable runtime"]
            PX[proxy.py 0.0.0.0:OOD_PORT]
            AP[Apache TLS 127.0.0.1:TLS_PORT<br/>loading gate + self-signed session cert]
            BE[backend 127.0.0.1:BACKEND_PORT<br/>/opt/app/start-backend.sh]
            OLL[ollama serve :OLLAMA_LOCAL_PORT<br/>AI apps only, loopback]
            APX[api_proxy.py :OLLAMA_API_PORT<br/>Bearer = session UUID]
        end
    end

    B -- https --> P -- http --> PX -- https --> AP -- http --> BE
    BE -. "Cline ext / AI apps" .-> APX --> OLL
```

- `before.sh` allocates **three** ports: `port`/`OOD_PORT` (the only
  node-facing listener), `TLS_PORT` (Apache, loopback),
  `BACKEND_PORT` (app, loopback) — collision-checked.
- Apache serves the baked loading page until
  `$TMPDIR/markov3-ood/ready` exists (the page polls `/__ood_ready`
  and auto-reloads); after `start-web.sh` confirms the backend health
  URL it touches `ready` and Apache proxies to the backend.
- The session TLS cert is generated per launch under `$TMPDIR`
  (SAN: localhost/127.0.0.1/hostname) — no private keys in the SIF.
- Ollama (AI apps only) listens on `127.0.0.1:$OLLAMA_LOCAL_PORT` —
  never exposed to the portal; only the in-container IDE talks to it.
- code-server auth: `--auth=password`; `view.html.erb` sets the `key`
  cookie and POSTs the password to `/login` (through the same chain).

##  Session lifecycle — what runs where

```mermaid
sequenceDiagram
    participant OOD as OOD portal
    participant BSH as before.sh (host)
    participant WR as script_wrapper (host)
    participant CTR as container.sh (in SIF)
    participant SVC as script.sh (in SIF)

    OOD->>BSH: stage session, run before.sh
    BSH->>BSH: find_port ×2, create_passwd,<br/>resolve working_dir
    OOD->>WR: run job script
    WR->>WR: write container.sh,<br/>re-export conn_params/env
    WR->>CTR: apptainer exec [--nv] sif bash container.sh
    CTR->>SVC: exec before.sh + script.sh inside image
    SVC->>SVC: seed model store, start ollama serve
    SVC->>SVC: stage Cline ext, seed ~/.cline/data,<br/>start api_proxy.py
    SVC->>SVC: exec code-server :port (foreground)
    OOD->>OOD: connection.yml written → Connect button
```

`submit.yml.erb` is `batch_connect: template: "basic"` + a
`script_wrapper` — the same shape as `ollama`. The wrapper is
the only host-side logic besides Slurm submission.

##  Inside the container — one session

```mermaid
flowchart TB
    subgraph SIF["rhel9-ollama.sif (singularity [--nv])"]
        CS[code-server 4.96.2<br/>/usr/local/software/code-server<br/>bound from host]
        OL[ollama serve<br/>/scratch runtime via<br/>~/.local/share/ondemand/ollama-webui symlink]
        GIT[git<br/>/usr/bin/git + git-core<br/>bound from host]
        APX2[api_proxy.py<br/>authenticated OpenAI API]
        CS -->|ext host| CE[Cline ext]
        CE -->|"openai provider<br/>127.0.0.1:$OLLAMA_API_PORT/v1"| APX2 --> OL
    end

    subgraph Scratch["/scratch/markov3/users/"]
        MS["$USER/ollama/models<br/>(persistent store)"]
        SEED["ollama-runtime/models<br/>(26G seed)"]
        RT["ollama-runtime/{bin,lib}"]
    end

    OL --> MS
    MS -. "cp -asn seed, idempotent" .- SEED
    OL -.-> RT
    MS -.->|"ollama pull lands here"| PULL[new models]
```

Bind rules that matter (learned the hard way):

- `/usr/local` IS bound here — needed for `code-server` + host tools —
  but it masks the image's `ollama`, so the scratch runtime is symlinked
  into `~/.local/share/ondemand/ollama-webui/{bin,lib}` (ollama-app trick).
  On images where `/usr/local` is *not* bound, the image's own
  `/usr/local/bin/ollama` is used directly.
- `/usr/bin/git` + `/usr/libexec/git-core` bound — the image ships no git.
- `OLLAMA_KEEP_ALIVE=-1`, `MAX_LOADED_MODELS=1`, `NUM_PARALLEL=1` —
  model stays in VRAM, RAM stays bounded.
- `unset VSCODE_IPC_HOOK_CLI` — a leaked value makes code-server try to
  act as a CLI client to a dead socket and exit.

##  Cline ↔ authenticated API ↔ Ollama wiring

```mermaid
flowchart LR
    subgraph CF["~/.cline/data (seeded each launch, merged not clobbered)"]
        GS["globalState.json<br/>provider: openai<br/>baseUrl: 127.0.0.1:$OLLAMA_API_PORT/v1<br/>model: qwen2.5-coder:32b"]
        SEC["secrets.json<br/>openAiApiKey = SESSION_ID (chmod 600)"]
    end
    CE2[Cline ext] --> GS & SEC
    CE2 -->|"Authorization: Bearer <session UUID>"| APX["api_proxy.py<br/>:OLLAMA_API_PORT"]
    APX -->|"401 if key wrong/missing"| X[reject]
    APX --> OLS["ollama :OLLAMA_LOCAL_PORT<br/>loopback only"]
```

Three settings were non-obvious and are load-bearing:

- **The API key is the OOD session UUID** — `api_proxy.py` requires
  `Authorization: Bearer <SESSION_ID>` on every request, then forwards
  to Ollama's loopback port. Ollama itself is never exposed.
- **Cline state is plain JSON** — `~/.cline/data/globalState.json` +
  `secrets.json`; `script.sh` merges provider/baseUrl/model/key each
  launch (session ports rotate), preserving task history and toggles.
- **`contextWindow: 131072`** in the modelInfo — Ollama's default
  `num_ctx` is 8192; long prompts 400 without it. KV cache scales with
  ctx — a 32B model at 128k wants ~40+GB, so large models spread across
  GPUs; the GPU-only partition rule makes this safe.

##  Choosing the pattern — decision arc

```mermaid
flowchart TD
    Q1{Needs a desktop GUI?} -->|yes| VNC["template: vnc + desktop container<br/>rhel9-ollama.sif (openwebui)<br/>fedora42-xfce.sif (chatoss — WebKitGTK4.1 doesn't exist for RHEL9)"]
    Q1 -->|no| Q2{Service already exists<br/>off-cluster?}
    Q2 -->|yes| PRX["proxy app<br/>container runs proxy.py only<br/>(cops)"]
    Q2 -->|no| SVC["service-in-container<br/>template: basic + script_wrapper<br/>(codeserver, ollama-webui)"]
    SVC --> Q3{Backend handles<br/>/rnode/ prefix?}
    Q3 -->|"relative URLs (code-server)"| DIRECT[direct bind :port — no proxy]
    Q3 -->|"absolute/base-path (codium-server)"| LP[in-container proxy.py<br/>re-adds BASE_PATH]
```

`LP` was the vscodium experiment — worked, but the webview shim +
resource path made it heavy; code-server's relative URLs avoid the
whole class of problems. **Deleted**; codeserver is the IDE path.

##  Failure map (what broke and why)

| Symptom | Root cause | Fix landed |
|---|---|---|
| `script.sh` ignored, service missing | `script_wrapper` under `script:` | must sit under `batch_connect:` |
| ollama binary vanished in container | host `/usr/local` bind masked image | scratch-runtime symlink into `~/…/ollama-webui` |
| code-server exits instantly | leaked `VSCODE_IPC_HOOK_CLI` | unset `VSCODE_*` in script.sh |
| Extension host SIGKILL ×3 | 4 GB job loading 8.5 GB model | `num_mem` default 16 GB + MAX_LOADED/NUM_PARALLEL=1 |
| "Download Git for Windows" | image has no git | bind `/usr/bin/git` + `git-core` |
| Continue sees no models | AUTODETECT probed `:11434` | `apiBase` = session port |
| "Failed to parse config" | empty `mcpServers/new-mcp-server.yaml` stub | delete stub (Continue UI quirk) |
| chat 400 `exceed_context_size` | ollama num_ctx=8192 default | `defaultCompletionOptions.contextLength` |
| GPU idle mid-chat, slow first token | 5-min keep_alive evicted model | `OLLAMA_KEEP_ALIVE=-1` |
| vscodium webview blank | product.json pointed at stale CDN commit | `webviewEndpoint` patch → own static route |
| vscodium Continue lagged | webview files via postMessage→EH | `/__wvres` HTTP route in proxy.py (moot now — app deleted) |
| ChatOSS AppImage `GLIBC_2.35`/`GLIBCXX_3.4.30` missing | AppImage bundles Ubuntu-built libs; also needs FUSE | use the **RPM** instead — binary needs only GLIBC_2.34 (RHEL 9-native) |
| ChatOSS RPM `libwebkit2gtk-4.1` missing | thin package links system WebKitGTK 4.1; RHEL9 ships only webkit2gtk3 (4.0) — not in AppStream/CRB/EPEL | `fedora42-xfce.sif` (Fedora has `webkit2gtk4.1` natively) |
| `dnf group install Xfce` "nothing provides libnotify…" | UBI public repos lack desktop libs | CWRU Satellite `register.sh` activation key unlocks real RHEL9 repos (needed for RHEL-based defs) |
| `--fakeroot`/`unshare -Ur` build "Error unpacking rpm" / `cpio: ENOTTY` | rpm payload unpack needs ioctls Lustre doesn't implement under userns | don't rpm inside the build at all — `%files`-inject the staged Apache tree (`$BUILD_ROOT/payload/apache/root`) and merge in `%post`; workspaces stay on scratch per policy |
| ChatOSS terminal shows `Singularity>` prompt | singularity leaks `PS1="Singularity> "` into container env | `export PS1='[\u@\h \W]\$ '` early in `script.sh` — children inherit |
| ChatOSS "Get started" cloud gate / manual Ollama URL | app has no backend configured on first launch | pre-seed `launch-ollama-host.json`, `custom-providers.json` (`/v1` OpenAI-compat), localStorage `chatoss.settings.v1.ollamaHost`+`chatoss.model.v1` |
| ChatOSS ollama "not wired / gets killed" | app's launch server spawns `ollama serve` itself from PATH — inherits `OLLAMA_HOST`, collides on the session port, dies | launcher watchdog re-runs `ollama serve` whenever `/api/version` stops answering — endpoint stays up whether our serve or the app's spawn owns the port |
| VNC app windows not maximized | (a) watchdog gated on `kill -0 $APP_PID` — wrapper launchers fork/exec → watchdog exits before windows map; (b) stale `displays.xml` under a redirected `XDG_CONFIG_HOME` shrinks xfwm4's workarea; (c) xfwm4 dead → wmctrl maximize no-ops | session-lifetime watchdog re-maximizes every pass + respawns xfwm4 if dead; desktop scripts delete stale `monitors.xml`/`displays.xml` under the *effective* XDG config path. Lockdown relaxed: normal titlebar/close, app quit ends the session |
| relion app: `module load relion` fails + no `relion` binary | no relion module exists; bioconda pkg ships only `relion_*` tools (`relion_schemegui` is the GUI) | extract `/opt/relion` env from `relion.sif` → `/scratch/.../relion-runtime`, bind at `/opt/relion` in the VNC session (prefix preserved → shebangs/RPATHs valid), launch `relion_schemegui prep`; seed upstream `Schemes/` templates + `RELION_SCRIPT_DIRECTORY` |
| bioconda relion python tools: `bad interpreter` | shebangs keep the conda-build prefix (`/opt/conda/conda-bld/...`) — pkg doesn't rewrite them | sed shebang → `/opt/relion/bin/python3` once in the scratch store |
| strict-Host backend (django) 400s through the chain | TLS apache `ProxyPreserveHost On` + `RewriteRule [P]` emits **two** Host headers (inbound + computed target) → downstream joins as `h, h` → `DisallowedHost` before ALLOWED_HOSTS is checked. Latent for every app; only Host-validating backends notice | app.conf `ProxyPreserveHost Off` + backend httpd `RequestHeader set Host "127.0.0.1"` + `unset X-Forwarded-Host`/`X-Forwarded-Proto` (cvat) |
| cvat backend rc=1 instantly | django settings `mkdir(BASE_DIR/…)` at import; `BASE_DIR=/opt/cvat` is read-only in the SIF | `CVAT_BASE_DIR=$HOME` (runtime home under `$TMPDIR`, subdirs symlinked to scratch store) |
| cvat concurrent-session collisions | image confs hardcode ports 5432/6379/6666/8181/8080 and `/tmp/supervisord`, `/tmp/cvat/uvicorn.sock` | per-session picked ports for every service + supervisord/nginx confs regenerated under `$RUN` in start-backend.sh |

##  Files that make an app

```
<app>/
├── form.yml             # widgets: partition (GPU-only), cores, mem, gpu, working_dir
├── submit.yml.erb       # Slurm natives + batch_connect script_wrapper (container)
├── manifest.yml         # name/category; icon.png auto-picked from app dir
├── icon.png             # official product logo
├── view.html.erb        # Connect button → /rnode/<host>/<port>/ (+ auth cookie)
├── info.html.erb        # session-log card while job runs
└── template/
    ├── before.sh.erb    # ports, secrets, working_dir resolution (runs on HOST)
    └── script.sh.erb    # service startup (runs INSIDE container)
```

GPU-only constraint (all AI apps): `type_partition` offers only
`markov_gpu`; `num_gpu` min/default 1 — CPU inference was unusable.

## STARTUP-PERF test deployment (scratch-only, Apptainer)

Full doc: `docs/SIF_STARTUP_TEST.md`. All Batch Connect apps point at
`/scratch/markov3/users/mxa1026/containers/sif/*.sif` and invoke the
OOD-managed Apptainer at
`/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer`
(there is no `apptainer` module/PATH entry). Test root layout, per-app
build/log/work dirs, and the bench harness live under
`/scratch/markov3/users/mxa1026/containers/` — see `APP_INVENTORY.md`,
`APP_IMAGE_MAP.md`, `BUILD_REPORT.md` there.

### Building images on this cluster (hard-won)

| Symptom | Cause | Working approach |
|---|---|---|
| `--fakeroot` "no valid mapping entry" | empty `/etc/subuid`+`subgid` | `unshare -Ur` (userns → fake root) |
| `unsquashfs` all threads `futex_do_wait` | unsquashfs 4.4 + userns on compute kernels | extract via `apptainer exec base.sif tar -C / --one-file-system -cf - . \| tar -x` |
| `unsquashfs` FATAL "failed to create hardlink" | hardlink ordering bug at any -processors count | same tar-pipe path |
| plain `squashfuse_ll` mount fails in Slurm job | fusermount blocked in job context | apptainer's setuid starter does the mount |
| `mount --bind /dev` in `unshare -Ur` → EPERM | `-Ur` alone does NOT create a mount ns | `unshare -Urmpf` (add `-m`) |
| bind-mounting real `/dev` in userns | devtmpfs owned by init userns | tmpfs `dev/` + `mknod` null/zero/urandom |
| `apptainer build dir.sif rootfs/` corrupts | apptainer 1.3 dir-packer tar bug | `mksquashfs -all-root` + `sif new` + `sif add --datatype 4 --parttype 1 --partfs 1 --partarch 2 --groupid 1` + `sif setprim 1` |
| tar extract FATALs on `/etc/shadow-` | unreadable files → nonzero exit | `tar --ignore-failed-read` + verify `rootfs/bin/bash` exists |
| micromamba solve 1h45m no progress | conda-forge+bioconda channels in one huge create | core create on conda-forge only; `micromamba install` bioconda pkgs as a second step, always with `r-base=<ver>` pinned (unpinned solves silently downgrade R) |

Build sources/scripts: everything lives on scratch under `$BUILD_ROOT`
(`/scratch/markov3/users/mxa1026/containers/`). Defs in
`definitions/<app>/`, `%files` sources in `sources/{common,apps/<app>}/`,
Apache payload in `payload/apache/root/`, per-base build helpers
(`build-local-inner.sh` + `post.sh`) inside `definitions/<base>/`,
workspaces in `build/<app>/`, images deployed to `sif/`. Per-app builds
run via `sbatch -J build-<app> containers/build-app.slurm <app>` (repo)
which stages `common-src`, puts `APPTAINER_TMPDIR` on node-local disk
(Lustre cannot create hardlinks under `unshare -Ur` — `bc_rstudio`
extraction fails otherwise), retries once, smoke-tests, and deploys to
`sif/<app>.sif` + `.sha256`. The old orchestration scripts
(`build-local.slurm`, `build-local-chroot.sh`, `bench-run.sh`,
`bench-launch.slurm`, `collect-timing.sh`, `gen.sh`) are recoverable
from git history (`git show cfd0c28^`) if needed again.

### Benchmark

`bench-launch.slurm <app> <sif> <ready-url|-> <cmd...>` wrote `T0..T5`
TSV + metadata to `$BUILD_ROOT/logs/<app>/spin/`; `collect-timing.sh`
aggregated bench TSVs and real OOD session `timing.tsv` files. Both
scripts lived in the removed repo `containers/` tree — recover from
`git show cfd0c28^` if benching resumes.
