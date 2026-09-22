#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=12G
#SBATCH --time=02:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/qgis-provision.log"

# Re-provision the qgis conda env on shared scratch. imaging.sif's baked
# /opt/envs/qgis is missing 25k files (micromamba extraction dropped the
# qt/qgis/proj plugin+data trees — masked by `|| echo WARN` at build).
# The env lives at its real scratch path; /scratch is bound in the app.

set -euo pipefail
APPTAINER=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
SIF=/scratch/markov3/users/mxa1026/containers/sif/imaging.sif
ENV=/scratch/markov3/users/qgis-runtime/env

export APPTAINER_BIND="/scratch,$HOME,$TMPDIR"
export APPTAINERENV_MAMBA_ROOT_PREFIX=/scratch/markov3/users/mxa1026/containers/cache/micromamba

$APPTAINER exec $SIF bash -eux <<'EOS'
ENV=/scratch/markov3/users/qgis-runtime/env
rm -rf "$ENV.new"
/usr/local/bin/micromamba create -y -p "$ENV.new" -c conda-forge qgis
# verify integrity vs manifests BEFORE swapping in — this is what the
# image build failed to do.
"$ENV.new/bin/python" - <<'PY'
import json, os, glob, sys
E = os.environ.get("QENV", "/scratch/markov3/users/qgis-runtime/env.new")
miss = pkgs = 0
for jf in glob.glob(E + "/conda-meta/*.json"):
    try: files = json.load(open(jf)).get("files") or []
    except Exception: continue
    if not files: continue
    pkgs += 1
    miss += sum(1 for f in files if not f.startswith("info/")
                and not f.endswith(".pyc") and not os.path.exists(os.path.join(E, f)))
print(f"integrity: {pkgs} pkgs, {miss} missing")
sys.exit(1 if miss > 100 else 0)
PY
"$ENV.new/bin/qgis" --version
[ -f "$ENV.new/plugins/platforms/libqxcb.so" ] || { echo "FATAL: libqxcb missing"; exit 1; }
[ -f "$ENV.new/share/proj/proj.db" ] || { echo "FATAL: proj.db missing"; exit 1; }
rm -rf "$ENV" && mv "$ENV.new" "$ENV"
echo "QGIS ENV PROVISIONED: $ENV"
EOS
echo "PROVISION COMPLETE"
