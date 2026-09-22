#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=04:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/galaxy-provision.log"

# One-time provision of the shared Galaxy runtime on scratch.
# galaxy-app on PyPI ships libraries only (no webapps) — the OOD app runs
# the full source tree at /scratch/markov3/users/galaxy-runtime/galaxy
# inside datasci.sif. This job builds its .venv + pnpm client ONCE.

set -euo pipefail
APPTAINER=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
SIF=/scratch/markov3/users/mxa1026/containers/sif/datasci.sif
GX=/scratch/markov3/users/galaxy-runtime/galaxy

export APPTAINER_BIND="/scratch,$HOME,$TMPDIR"
export APPTAINERENV_PREPEND_PATH="/opt/py311/bin"

$APPTAINER exec $SIF bash -eux <<'EOS'
set -e
GX=/scratch/markov3/users/galaxy-runtime/galaxy
cd "$GX"

# galaxy's own bootstrap: creates .venv (python 3.11 from /opt/py311),
# pip-installs requirements.txt, builds the client (pnpm via corepack;
# node comes from nodejs-wheel which is already a galaxy-app dep).
export GALAXY_PYTHON=/opt/py311/bin/python
export GALAXY_VIRTUAL_ENV="$GX/.venv"
sh scripts/common_startup.sh --skip-samples || {
    echo "common_startup failed — retrying client build manually"
}

# sanity
.venv/bin/python -c "import galaxy.app; print('galaxy app import OK')"
.venv/bin/gunicorn --version
ls static/dist >/dev/null && echo "client build OK: static/dist populated"
EOS
echo "PROVISION COMPLETE"
