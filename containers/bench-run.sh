#!/usr/bin/env bash
# Drive STARTUP-PERF bench runs: N runs per app, logs under
# $BUILD_ROOT/logs/<app>/spin/. Cold = first run; subsequent = warm.
#
#   bench-run.sh <app> <runs>
#
# Each app's probe command below must exit 0 once the app is "up enough"
# to answer its readiness check inside the image — we measure container
# start + binary exec, not full app init (that's measured by the real
# OOD launches via timing.tsv in session dirs).
set -u
APP="${1:?usage: bench-run.sh <app> <runs>}"
RUNS="${2:-3}"
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
SIFD="$BUILD_ROOT/sif"
HERE="$(cd "$(dirname "$0")" && pwd)"

# app -> sif + in-image smoke command (proves the baked runtime execs)
declare -A SIF=( [rshiny]=rshiny.sif [datasci]=datasci.sif [imaging]=imaging.sif
  [paraview]=paraview.sif [spark]=spark.sif [pluto]=pluto.sif [vllm]=vllm.sif
  [codeserver]=codeserver.sif [relion-test]=relion-test.sif
  [rhel9-xfce]=rhel9-xfce.sif [rhel9-ollama]=rhel9-ollama.sif
  [fedora42-xfce]=fedora42-xfce.sif [bc_jupyter]=bc_jupyter.sif
  [bc_rstudio]=bc_rstudio.sif [rhel9-gnome]=rhel9-gnome.sif )
declare -A CMD=(
  [rshiny]="/opt/rshiny/bin/Rscript -e 'library(shiny);cat(as.character(packageVersion(\"shiny\")))'"
  [datasci]="/opt/envs/mlflow/bin/mlflow --version"
  [imaging]="/opt/envs/cellprofiler/bin/python -c 'import cellprofiler' && /opt/envs/napari/bin/napari --version && test -x /opt/fiji/ImageJ-linux64"
  [paraview]="env QT_QPA_PLATFORM=offscreen /opt/paraview/bin/pvpython --version"
  [spark]="/opt/spark/bin/python -c 'import pyspark;print(pyspark.__version__)'"
  [pluto]="env JULIA_DEPOT_PATH=/scratch/markov3/users/mxa1026/containers/tmp/jdepot:/opt/pluto-depot /opt/pluto/bin/julia -e 'using Pluto;println(Pluto.VERSION)'"
  [vllm]="/opt/envs/vllm/bin/python -c 'import vllm;print(vllm.__version__)'"
  [codeserver]="/opt/code-server/bin/code-server --version"
  [relion-test]="/opt/envs/himena/bin/himena --version"
  [rhel9-xfce]="xfwm4 --version"
  [rhel9-ollama]="ollama --version"
  [fedora42-xfce]="ls -l /usr/bin/chatoss /usr/bin/chat-oss"
  [bc_jupyter]="/opt/jvenv/bin/jupyter --version"
  [bc_rstudio]="/usr/lib/rstudio-server/bin/rserver --version"
  [rhel9-gnome]="gnome-shell --version" )

IMG="${SIF[$APP]:-$APP.sif}"
[ -f "$SIFD/$IMG" ] || { echo "no sif for $APP ($SIFD/$IMG)"; exit 1; }
C="${CMD[$APP]:-true}"

GPU=""; [ "$APP" = "vllm" ] || [ "$APP" = "codeserver" ] && GPU="-p markov_gpu --gres=gpu:1 --export=ALL,NV=1"
for i in $(seq 1 "$RUNS"); do
    sbatch $GPU -J "bench-$APP" "$HERE/bench-launch.slurm" "$APP" "$SIFD/$IMG" "-" "$C"
done
echo "queued $RUNS bench runs for $APP ($IMG)"
