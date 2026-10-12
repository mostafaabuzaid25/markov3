# SIF Startup-Performance Test

**Status: TEST/DEVELOPMENT OVERRIDE — not a production change.**

Production images live under `/usr/local/ha/containers/` (per `rule.md`).
For this startup-time benchmark, **every** Batch Connect app points at a SIF
under the scratch test root:

```
BUILD_ROOT=/scratch/markov3/users/mxa1026/containers
├── sif/          # all test + copied production images (*.sif + .sha256)
├── build/<app>/  # per-image build workspaces (rootfs, base.sif copies)
├── work/<app>/   # per-app session work dirs
├── cache/        # apptainer/pip/conda/micromamba/r/julia/npm/huggingface
├── tmp/          # APPTAINER_TMPDIR
├── logs/<app>/   # build.log + spin/ benchmark runs
├── definitions/<app>/  # exact def/post.sh snapshot per build
├── runtime/<app>/      # app runtime state (scratch-only rule)
├── APP_INVENTORY.md
├── APP_IMAGE_MAP.md
└── BUILD_REPORT.md
```

Test runtime is **Apptainer 1.3.0** (the OOD-managed install at
`/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer` —
present on login + compute nodes; there is no Lmod module and no `apptainer`
on PATH). Submits invoke it directly and export `APPTAINER_BIND`.

Every re-pointed `submit.yml.erb` carries a `# STARTUP-PERF TEST IMAGE`
comment so the override is greppable and reversible.

## Launch path under test

```
OOD Launch → Slurm alloc → apptainer run <sif> → app exec → readiness → Connect
```

Nothing else: no venv creation, no `pip install`, no `install.packages`,
no conda solve, no downloads, no compiles at launch.

## Timing model

Each converted app writes `timing.tsv` in the session dir; the bench harness
(`bench-launch.slurm`, formerly in the repo `containers/` tree — recover
from `git show cfd0c28^`) writes the same TSV under
`$BUILD_ROOT/logs/<app>/spin/<timestamp>.tsv`:

| Marker | Meaning |
|---|---|
| `T0_wrapper_start` | job script begins on compute node (allocation done) |
| `T1_singularity_invoke` | apptainer invoked (name kept for collector compat) |
| `T2_container_start` | first line inside the container script |
| `T3_app_launch` | app process exec'd |
| `T4_ready`/`T4_timeout` | readiness probe answered (HTTP or window) |

Queue wait is **not** in spin time — measured separately via sacct.

```
container_start_ms = T2 - T1
app_start_ms       = T4 - T3
total_spin_ms      = T4 - T0
queue_wait_s       = (sacct Start) - (sacct Submit)
```

Cold = first launch on a node (SIF not page-cached); warm = repeat launch.

## Image map

**Runtime model (current):** every app runs its own `sif/<app>.sif`.
The images below are **build bases only** — no app submits them at
runtime (rule.md §2). Each app SIF bakes the base + app payload.

| Build base | Apps built on it | Baked runtime carried into app SIFs |
|---|---|---|
| `rshiny.sif` | radiant, esquisse, pavian, shinymethyl, isee, idep, shinygo, start, covid19, drawcell, druginteract | R 4.5 + shiny + CRAN/Bioconda pkgs at `/opt/rshiny`; app sources at `/opt/apps/` (idep, shinygo, start); radiant/pavian via minicran at build |
| `datasci.sif` | mlflow, ray, tensorboard, galaxy, bc_pluto, bc_spark | `/opt/envs/<app>` micromamba envs |
| `imaging.sif` | napari, fiji, qgis, cellprofiler | `/opt/envs/<app>` conda envs + `/opt/fiji` + JRE 11 (xfce/VNC stack from rhel9-xfce) |
| `bc_paraview.sif` | paraview | `/opt/paraview` binary kit 6.0.1 |
| `bc_spark.sif` | spark | `/opt/spark` conda env: openjdk 21, pyspark 4.0.1, jupyterlab |
| `bc_pluto.sif` | pluto | `/opt/pluto` julia + Pluto precompiled in `/opt/pluto-depot` |
| `bc_codeserver.sif` | codeserver | `/opt/code-server` 4.96.2 + git (ollama/webui-venv from rhel9-ollama base) |
| `rhel9-xfce.sif` (→`_noxattr` build base) | matlab, mathematica, ansys_workbench, cops, relion, octave, mkdocs… | xfce/VNC stack; vendor trees stay bound |
| `rhel9-ollama.sif` (→`_noxattr`) | openwebui, bc_codeserver | ollama + `/opt/webui-venv` baked |
| `fedora42-xfce.sif` (→`_noxattr`) | chatoss, devindesktop, eclipse, pycharm, clion, netbeans, nsightcompute, nsightsystems, openscience, octave | xfce/VNC + newer glibc |
| `bc_jupyter.sif` (→`_noxattr`) | jupyter | jvenv baked; user-selected modules kept |
| `bc_rstudio.sif` (→`_noxattr`) | rstudio | rserver baked; R_VERSION is user-selected module (documented exception) |
| `rhel9-gnome.sif` (→`_noxattr`) | desktop (gnome flavor → `desktop-gnome.sif`) | gnome variant of the desktop product |

## Exceptions

| App | Reason |
|---|---|
| jupyter, rstudio | User picks module-provided runtime per launch — legitimate form feature |
| matlab, mathematica, ansys_workbench | Proprietary — vendor trees stay host-bound (license); each still runs its own `<app>.sif` for the VNC stack |
| cops | External-service proxy (COPS appliance) — own `cops.sif`, no app deps |
| vllm, openwebui, codeserver, chatoss | User-selected models download to scratch at runtime (HF/ollama caches) — software deps baked |
| activejobs, module_browser, myjobs, projects, shell, dashboard | NATIVE_OOD_APP — Rails/Passenger plugins, no Batch Connect job |

## Build commands

```sh
cd /home/mxa1026/ondemand/dev/markov3/containers
# docker-bootstrap defs (rockylinux:9):
sbatch -J build-<name> build-test.slurm <name>
# localimage-derived defs (base SIF + post.sh):
sbatch -J build-<name> build-local.slurm <name> <base-sif> <name>/post.sh
```

All builds run on `markov_cpu` Slurm nodes with workspaces/caches under
`BUILD_ROOT` only. `--fakeroot` is unusable (no `/etc/subuid` mappings) —
builds run inside `unshare -Ur` instead. For localimage builds, the base SIF
is extracted via `apptainer exec … tar | tar -x` (the cluster's old
`unsquashfs` 4.4 deadlocks or hardlink-fails on these images, and plain
`squashfuse_ll` can't open `/dev/fuse` inside a Slurm job), post steps run in
a `unshare -Ur` chroot, and the tree is repacked with `apptainer build`.

## Manifests

- `sif/manifest.tsv` — regenerated by `gen-manifest.sh` (was in repo
  `containers/`; recover from `git show cfd0c28^` if needed)
- `APP_INVENTORY.md`, `APP_IMAGE_MAP.md`, `BUILD_REPORT.md` at BUILD_ROOT
- `collect-timing.sh` — aggregates bench + OOD session timings (same
  git-history note)
