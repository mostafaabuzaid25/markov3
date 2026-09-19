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

- Proxy app: `mxa1026_cops/submit.yml.erb`
- Service-in-container: `mxa1026_ollama`, `mxa1026_codeserver`
- VNC desktop: `mxa1026_ollama/submit.yml.erb` (`template: "vnc"`)
