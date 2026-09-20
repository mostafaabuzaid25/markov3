% AI OOD Apps on Markov3 — Architecture

How the AI/LLM interactive apps (`mxa1026_codeserver`, `mxa1026_ollama`,
`mxa1026_chatoss` WIP) are built: the request path, the session anatomy,
the Continue↔Ollama wiring, and the failure modes that shaped it.

Hard rule for all of it: see [rule.md](rule.md) — services run **inside**
the Singularity container, always.

---

##  Request path — browser to compute node

```mermaid
flowchart LR
    subgraph Browser
        B[Browser tab]
        SW[webview service worker]
    end

    subgraph Portal["OOD web node"]
        P["/rnode/&lt;host&gt;/&lt;port&gt;/…<br/>(strips prefix, forwards)"]
    end

    subgraph Node["Compute node (Slurm job)"]
        subgraph Ctr["rhel9-ollama.sif"]
            IDE[code-server :PORT]
            OLL[ollama serve :OLLAMA_LOCAL_PORT]
        end
    end

    B -- https --> P -- http --> IDE
    IDE -. "Continue ext" .-> OLL
    B -.-> SW
```

- `before.sh` picks `port` (public endpoint) and `OLLAMA_LOCAL_PORT`
  (collision-checked) on the host before the container starts.
- code-server listens `0.0.0.0:$port`; the OOD portal forwards
  `/rnode/<host>/<port>/…` to it after stripping the prefix — works
  natively because code-server emits relative URLs.
- Ollama listens on `127.0.0.1:$OLLAMA_LOCAL_PORT` — never exposed to
  the portal; only the in-container IDE talks to it.
- Auth: `code-server --auth=password`; `view.html.erb` sets the `key`
  cookie and POSTs the password to `/login`.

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
    WR->>CTR: singularity run [--nv] sif bash container.sh
    CTR->>SVC: exec before.sh + script.sh inside image
    SVC->>SVC: seed model store, start ollama serve
    SVC->>SVC: stage Continue ext, write ~/.continue/config.yaml
    SVC->>SVC: exec code-server :port (foreground)
    OOD->>OOD: connection.yml written → Connect button
```

`submit.yml.erb` is `batch_connect: template: "basic"` + a
`script_wrapper` — the same shape as `mxa1026_ollama`. The wrapper is
the only host-side logic besides Slurm submission.

##  Inside the container — one session

```mermaid
flowchart TB
    subgraph SIF["rhel9-ollama.sif (singularity [--nv])"]
        CS[code-server 4.96.2<br/>/usr/local/software/code-server<br/>bound from host]
        OL[ollama serve<br/>/scratch runtime via<br/>~/.local/share/ondemand/ollama-webui symlink]
        GIT[git<br/>/usr/bin/git + git-core<br/>bound from host]
        CS -->|ext host| CE[Continue ext]
        CE -->|"apiBase: 127.0.0.1:$OLLAMA_LOCAL_PORT"| OL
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

##  Continue ↔ Ollama wiring

```mermaid
flowchart LR
    subgraph CF["~/.continue/config.yaml (regenerated each launch)"]
        M1["explicit models<br/>llama3.2:1b, qwen2.5-coder:32b,<br/>deepseek-r1:8b, …"]
        M2["model: AUTODETECT<br/>apiBase: 127.0.0.1:$PORT<br/>contextLength: 16384"]
    end
    CE2[Continue ext host] --> M1 & M2 --> OLS["ollama :OLLAMA_LOCAL_PORT"]
    M2 -.->|"lists /api/tags → every model<br/>incl. mid-session pulls"| OLS
```

Two settings were non-obvious and are load-bearing:

- **`apiBase` on AUTODETECT** — without it Continue probes the default
  `11434` and finds nothing; the session port is dynamic.
- **`defaultCompletionOptions.contextLength`** — Ollama's model default
  is `num_ctx 8192`; deepseek chats were 400ing on 9k-token prompts.
  Set to `131072` (128k, each model's architectural max) on every chat
  model + AUTODETECT. KV cache scales with ctx — a 32B model at 128k
  wants ~40+GB, so large models spread across GPUs; the GPU-only
  partition rule makes this safe.

##  Choosing the pattern — decision arc

```mermaid
flowchart TD
    Q1{Needs a desktop GUI?} -->|yes| VNC["template: vnc<br/>+ rhel9-xfce.sif<br/>(mxa1026_ollama desktop)"]
    Q1 -->|no| Q2{Service already exists<br/>off-cluster?}
    Q2 -->|yes| PRX["proxy app<br/>container runs proxy.py only<br/>(mxa1026_cops)"]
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

##  Files that make an app

```
mxa1026_<app>/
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
