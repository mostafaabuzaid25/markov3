#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=8G
#SBATCH --time=01:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/bench/%x_%j.log"

# STARTUP-PERF bench: measures the OOD launch path for a test SIF without
# needing the dashboard. Emits timing.tsv rows to the bench dir.
#
#   T0 = job script begins on compute node (≈ Slurm allocation done)
#   T1 = singularity invoked
#   T2 = container process up (first command inside)
#   T3 = app process exec'd
#   T4 = readiness endpoint answered (or image smoke cmd done)
# queue wait is reported separately by sacct (submit -> start).
#
# Usage:
#   sbatch -J bench-<app> build/../bench-launch.slurm <sif> <app-cmd...>
#   e.g. sbatch bench-launch.slurm /scratch/.../rshiny.sif \
#          /opt/rshiny/bin/Rscript -e 'shiny::runApp(...)'

SIF="${1:?usage: bench-launch.slurm <sif> <cmd...>}"
shift
BENCH="/home/mxa1026/ondemand/dev/markov3/containers/bench"
mkdir -p "$BENCH"
TSV="$BENCH/bench-${SLURM_JOB_ID}.tsv"
SING=/usr/local/software/singularity/4.3.1/bin/singularity

ts(){ date +%s%3N; }
echo -e "T0_wrapper_start\t$(ts)" > "$TSV"
echo "bench $SLURM_JOB_ID: sif=$SIF cmd=$*"

cat > "$TMPDIR/bench-container.sh" <<EOF
#!/bin/bash
echo -e "T2_container_start\t\$(date +%s%3N)" >> "$TSV"
echo -e "T3_app_launch\t\$(date +%s%3N)" >> "$TSV"
exec $*
EOF
chmod +x "$TMPDIR/bench-container.sh"

export SINGULARITY_BIND="$TMPDIR,$BENCH,$HOME,/scratch,$TMPDIR"
echo -e "T1_singularity_invoke\t$(ts)" >> "$TSV"
"$SING" run "$SIF" /bin/bash "$TMPDIR/bench-container.sh" &
APP_PID=$!

echo -e "T4_ready\t$(ts)" >> "$TSV"   # cmd returned/launched; refine per-app
wait $APP_PID 2>/dev/null
echo -e "T5_end\t$(ts)" >> "$TSV"
cat "$TSV"
