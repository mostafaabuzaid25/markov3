# matlab.sif
- Base: `rhel9-xfce.sif` (build stage only — final runtime is this SIF)
- Type: vnc
- Build: `sbatch ../build-app.slurm matlab` or `./build.sh`
- Common layer: `/opt/ood` (proxy, Apache conf, loading page, cert gen,
  supervisor, bashrc, hostinfo)
- User state: `/scratch/markov3/users/$USER/apps/matlab/` (mutable data only)
- Session state: `$TMPDIR/markov3-ood/` (ephemeral)
