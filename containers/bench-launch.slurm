#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=8G
#SBATCH --time=01:00:00
#SBATCH -o "/scratch/markov3/users/mxa1026/containers/logs/bench/%x_%j.log"

# STARTUP-PERF bench — mimics the OOD launch path with Apptainer.
#   T0 = job script begins on compute node (≈ Slurm allocation done)
#   T1 = apptainer invoked
#   T2 = container process up (first command inside)
#   T3 = app process exec'd
#   T4 = readiness probe answered (or cmd completed for non-web smoke)
# Queue wait is derived separately from sacct (submit -> start).
#
# Usage:
#   sbatch -J bench-<app> bench-launch.slurm <app> <sif> <ready-url|-> <cmd...>
#   ready-url: URL polled until HTTP-ok ('-' = no probe; T4 = cmd exit)

APP="${1:?usage: bench-launch.slurm <app> <sif> <ready-url|-> <cmd...>}"
SIF="${2:?missing sif}"; URL="${3:?missing ready-url or -}"; shift 3
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
LOGDIR="$BUILD_ROOT/logs/$APP/spin"
mkdir -p "$LOGDIR"
TS="$(date +%Y%m%dT%H%M%S)-$$"
LOG="$LOGDIR/${TS}.log"
TSV="$LOGDIR/${TS}.tsv"
APPTAINER="/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer"
export APPTAINER_CACHEDIR="$BUILD_ROOT/cache/apptainer"
export APPTAINER_TMPDIR="$BUILD_ROOT/tmp/apptainer"

ms(){ date +%s%3N; }
echo -e "T0_wrapper_start\t$(ms)" > "$TSV"
{
echo "APP=$APP JOB_ID=$SLURM_JOB_ID NODE=$SLURMD_NODENAME"
echo "IMAGE=$SIF SIZE=$(stat -c%s "$SIF" 2>/dev/null)"
echo "SHA256=$(cat "$SIF.sha256" 2>/dev/null | cut -d' ' -f1)"
} | tee "$LOG"

cat > "$BUILD_ROOT/tmp/bench-$SLURM_JOB_ID.sh" <<INNER
#!/bin/bash
echo -e "T2_container_start\t\$(date +%s%3N)" >> "$TSV"
echo -e "T3_app_launch\t\$(date +%s%3N)" >> "$TSV"
exec $*
INNER
chmod +x "$BUILD_ROOT/tmp/bench-$SLURM_JOB_ID.sh"

export APPTAINER_BIND="$BUILD_ROOT,$HOME,/scratch"
NV="${NV:-0}"; [ "$NV" = "1" ] && NVF="--nv" || NVF=""
echo -e "T1_singularity_invoke\t$(ms)" >> "$TSV"
"$APPTAINER" exec $NVF "$SIF" /bin/bash "$BUILD_ROOT/tmp/bench-$SLURM_JOB_ID.sh" &
APP_PID=$!

if [ "$URL" != "-" ]; then
    for i in $(seq 1 480); do
        curl -fsS "$URL" >/dev/null 2>&1 && { echo -e "T4_ready\t$(ms)" >> "$TSV"; break; }
        sleep 0.25
    done
    grep -q T4_ready "$TSV" || echo -e "T4_timeout\t$(ms)" >> "$TSV"
    kill $APP_PID 2>/dev/null
else
    wait $APP_PID 2>/dev/null
    echo -e "T4_ready\t$(ms)" >> "$TSV"
fi
echo -e "T5_end\t$(ms)" >> "$TSV"
cat "$TSV" | tee -a "$LOG"
rm -f "$BUILD_ROOT/tmp/bench-$SLURM_JOB_ID.sh"
