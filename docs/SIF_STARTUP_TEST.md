# SIF Startup-Performance Test

**Status: TEST/DEVELOPMENT OVERRIDE — not a production change.**

Production images live under `/usr/local/ha/containers/` (per `rule.md`).
For this startup-time benchmark, converted apps point at dependency-complete
test images under:

```
/scratch/markov3/users/mxa1026/containers/
```

Every re-pointed `submit.yml.erb` carries a `# STARTUP-PERF TEST IMAGE`
comment so the override is greppable and reversible.

## Launch path under test

```
OOD Launch → Slurm alloc → singularity run <sif> → app exec → readiness → Connect
```

Nothing else: no venv creation, no `pip install`, no `install.packages`,
no conda solve, no downloads, no compiles at launch.

## Timing model

Each converted app writes `timing.tsv` in the session dir:

| Marker | Meaning |
|---|---|
| `T0_wrapper_start` | job script begins on compute node (allocation done) |
| `T1_singularity_invoke` | singularity invoked |
| `T2_container_start` | first line inside the container script |
| `T3_app_launch` | app process exec'd |
| `T4_ready`/`T4_timeout` | readiness probe answered (HTTP or window) |

Queue wait is **not** in spin time — measure separately via
`sacct -j <job> --format=Submit,Start,Eligible`.

Derived:

```
container_start_ms = T2 - T1
app_start_ms       = T4 - T3
total_spin_ms      = T4 - T0
queue_wait_s       = (sacct Start) - (sacct Submit)
```

Cold = first launch on a node (SIF not page-cached); warm = repeat launch.

## Image map

| Test SIF | Base | Apps | Baked runtime |
|---|---|---|---|
| `rshiny.sif` | ubuntu:24.04 + micromamba | radiant, esquisse, pavian, shinyheatmaply, shinymethyl, isee, idep, shinygo, start, example_shiny | R 4.5 + shiny + CRAN/Bioconda pkgs at `/opt/rshiny`; app sources at `/opt/apps/` (idep, shinygo, start); radiant via minicran at build |
| `datasci.sif` | rockylinux:9 | mlflow, gradio, streamlit, label-studio, dask, ray, tensorboard, galaxy | `/opt/envs/<app>` pip venvs on `/opt/py311` |
| `imaging.sif` | localimage rhel9-xfce.sif | napari, fiji, qgis, cellprofiler | `/opt/envs/<app>` conda envs + `/opt/fiji` + JRE 11 (xfce/VNC stack from base) |
| `paraview.sif` | localimage rhel9-xfce.sif | paraview | `/opt/paraview` binary kit 6.0.1 |
| `spark.sif` | rockylinux:9 | spark | `/opt/spark` conda env: openjdk 21, pyspark 4.0.1, jupyterlab |
| `pluto.sif` | rockylinux:9 | pluto | `/opt/pluto` julia + Pluto precompiled in `/opt/pluto-depot` |
| `vllm.sif` | rockylinux:9 | vllm | `/opt/envs/vllm` vllm + torch/CUDA wheels |
| `codeserver.sif` | localimage rhel9-ollama.sif | codeserver | `/opt/code-server` 4.96.2 + git (ollama/webui-venv from base) |
| `relion-test.sif` | localimage relion.sif | relion | `/opt/envs/himena` himena + himena-relion GUI |

## Apps kept on production images (already dependency-complete)

| App | Image | Notes |
|---|---|---|
| jupyter | `bc_jupyter.sif` | `/opt/jvenv` baked; optional user R modules kept |
| rstudio | `bc_rstudio.sif` | rserver baked; `R_VERSION` is a **user-selected** module — documented exception (user-chosen runtime, not a fixed dep) |
| openwebui | `rhel9-ollama.sif` | ollama + open-webui + firefox baked |
| chatoss | `fedora42-xfce.sif` | ChatOSS RPM baked at build |
| desktop | per-form `#{desktop}.sif` | desktop itself is the product |

## Exceptions (not converted)

| App | Reason |
|---|---|
| matlab, mathematica, ansys_workbench | Proprietary — vendor trees stay host-bound (license). No runtime installs either way; timing instrumented |
| chimerax | License-gated binary; no local payload to bake. `chimerax-runtime` on scratch is empty — app was already broken |
| cops | External-service proxy (COPS appliance) — no app deps |
| activejobs, module_browser, myjobs, projects, shell | System Rails apps — no containers |

## Build commands

```sh
cd /home/mxa1026/ondemand/dev/markov3/containers
sbatch -J build-<name> build-test.slurm <name>
```

`build-test.slurm` builds in node-local `$TMPDIR` via
`unshare -Ur singularity build` (cluster has no `/etc/subuid` mappings, so
`--fakeroot` fails; userns gives fake-root instead), smoke-tests the SIF,
then deploys to the scratch test dir with a `.sha256` sidecar.

## Manifest

`/scratch/markov3/users/mxa1026/containers/manifest.tsv` —
regenerate with `containers/gen-manifest.sh` after builds complete.
