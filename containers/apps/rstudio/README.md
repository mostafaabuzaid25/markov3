# rstudio.sif
- Base: `bc_rstudio-fixed.sif` (build stage only — final runtime is this SIF)
- Type: web
- Build: `sbatch ../build-app.slurm rstudio` or `./build.sh`
- Common layer: `/opt/ood` (proxy, Apache conf, loading page, cert gen,
  supervisor, bashrc, hostinfo)
- User state: `/scratch/markov3/users/$USER/apps/rstudio/` (mutable data only)
- Session state: `$TMPDIR/markov3-ood/` (ephemeral)
