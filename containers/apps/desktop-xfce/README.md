# desktop-xfce.sif
- Base: `rhel9-xfce.sif` (build stage only — final runtime is this SIF)
- Type: vnc
- Build: `sbatch ../build-app.slurm desktop-xfce` or `./build.sh`
- Common layer: `/opt/ood` (proxy, Apache conf, loading page, cert gen,
  supervisor, bashrc, hostinfo)
- User state: `/scratch/markov3/users/$USER/apps/desktop-xfce/` (mutable data only)
- Session state: `$TMPDIR/markov3-ood/` (ephemeral)
