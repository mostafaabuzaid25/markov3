% EasyBuild Package Installs on Markov3 (easyinstall.sh)

Use `easyinstall.sh` to install a software package into the cluster module
tree when `module spider <pkg>` shows it missing. The script searches the
EasyBuild easyconfig index, submits the two-stage Slurm install
(`icosa_2026_2` then `2080all_2026_2`), tails the live `.out` log, and
verifies the module afterwards with `module spider`.

Location: `/home/mxa1026/ondemand/dev/markov3/easyinstall.sh`

## Usage

```bash
./easyinstall.sh <package>          # interactive: pick an EasyConfig
./easyinstall.sh -y <package>       # non-interactive: auto-pick newest match
./easyinstall.sh -f <package>       # force: skip the already-installed check
./easyinstall.sh -h                 # usage
```

## Behavior

1. Loads `EasyBuild/5.3.0`; exits with a clear error if it cannot.
2. Checks `module spider <package>` first — if the module already exists,
   prints the installed versions and exits (unless `-f`/`--force`).
3. Searches easyconfigs by filename substring; falls back to a full
   `eb -S` content search so packages whose filename doesn't contain the
   name are still found.
4. Lets you pick an EasyConfig (or auto-picks the newest with `-y`).
5. Submits stage 1 (`icosa_2026_2_install.slurm`) and only submits stage 2
   (`2080all_2026_2_install.slurm`) after stage 1 completes successfully.
6. Live-tails the job's `*_<jobid>.out` under
   `/mnt/vstor/admin/EasyBuild/logs/*/*`.
7. Verifies with `module spider` + a `module load` test and prints the
   `module load` line for the user.

## When to use

- A user or OOD app needs a module that `module spider` can't find.
- Before writing a custom build recipe — check the easyconfig index first.

## Paths

- Slurm install scripts: `/mnt/vstor/admin/EasyBuild/scripts/`
- Logs: `/mnt/vstor/admin/EasyBuild/logs/{icosa,2080all}/2026_2/*_<jobid>.out`

## Notes

- Must run on a node where `module`, `sbatch`, `squeue`, `sacct`, and
  `eb` are available (the login node).
- Stage 2 only runs if stage 1 exits `COMPLETED` with `0:0` **and** the
  log has no `== FAILED` marker — the wrappers always exit 0, so the
  script greps the log for EasyBuild failures.
- CUDA easyconfigs auto-pass `--accept-eula-for=CUDA` via the wrapper's
  `$3` ("easybuild optional arguments") slot — without it, eb aborts with
  "The End User License Agreement (EULA) for CUDA is currently not
  accepted!"
- Checksum failures mean a corrupt cached tarball under
  `/usr/local/easybuild_5/sources/<x>/<pkg>/` — delete it and re-run.
- Module name is derived from the easyconfig filename
  (`Name-version-toolchain.eb` → `Name/version-toolchain`); there is no
  reliable `eb` flag to query it.
- A failed stage prints the last 100 log lines plus `sacct`/`scontrol`
  commands for debugging.
