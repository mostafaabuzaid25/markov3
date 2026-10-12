#!/bin/bash
# emu-run.sh <app> — emulate an OOD Batch Connect session for <app> on a
# compute node, exercising the CURRENT repo templates without a browser.
#
# Method: take the app's most recent real session dir as scaffold (OOD's
# rendered batch-connect machinery: vncserver, websockify, connection.yml,
# container.sh generation), re-render before.sh + script.sh from the
# repo's .erb templates, then sbatch the wrapper. Output.log in the emu
# dir shows the same evidence a dashboard session would.
set -euo pipefail
APP="${1:?usage: emu-run.sh <app>}"
REPO=/home/mxa1026/ondemand/dev/markov3
DATA=/home/mxa1026/ondemand/data/sys/dashboard/batch_connect/dev
EMU_ROOT=/scratch/markov3/users/mxa1026/emu-sessions
EMU=$EMU_ROOT/$APP-$(date +%Y%m%d-%H%M%S)
mkdir -p "$EMU"

SRC=$(ls -dt "$DATA/$APP"/output/*/ 2>/dev/null | head -1)
[ -n "$SRC" ] || { echo "no prior session dir for $APP"; exit 1; }
OLDUUID=$(basename "$(dirname "$SRC/job_script_content.sh")")
cp "$SRC/job_script_content.sh" "$EMU/job_script_content.sh"
cp -a "$SRC/desktops" "$EMU/" 2>/dev/null || true
# repo desktop overrides beat the scaffold (per-app desktops/*.sh)
if [ -d "$REPO/$APP/template/desktops" ]; then
    mkdir -p "$EMU/desktops"
    cp -a "$REPO/$APP/template/desktops/." "$EMU/desktops/"
fi
cp "$SRC/vnc.passwd" "$EMU/" 2>/dev/null || true
cp "$SRC/user_defined_context.json" "$EMU/" 2>/dev/null || echo '{}' > "$EMU/user_defined_context.json"

# render current templates
python3 - "$EMU" "$REPO" "$APP" <<'PY'
import json, sys, os
sys.path.insert(0, "/home/mxa1026/ondemand/dev/markov3/containers/emu")
from mini_erb import Render
emu, repo, app = sys.argv[1:4]
ctx = json.load(open(f"{emu}/user_defined_context.json"))
ctx["session"] = {"id": os.path.basename(emu), "staged_root": emu}
r = Render(ctx)
for tpl, out in [("before.sh.erb", "before.sh"), ("script.sh.erb", "script.sh")]:
    p = f"{repo}/{app}/template/{tpl}"
    if os.path.exists(p):
        txt = r.render(open(p).read())
        open(f"{emu}/{out}", "w").write(txt)
        os.chmod(f"{emu}/{out}", 0o755)
PY
# verbatim template assets (non-.erb, non-desktops) OOD stages at submit time
if [ -d "$REPO/$APP/template" ]; then
    find "$REPO/$APP/template" -maxdepth 1 -type f ! -name '*.erb' -exec cp -a {} "$EMU/" \;
fi
python3 - "$EMU" <<'PY'
import sys, re, os
emu = sys.argv[1]
# retarget every absolute session-dir path in the wrapper at the emu dir
p = f"{emu}/job_script_content.sh"
s = open(p).read()
s = re.sub(r'/home/mxa1026/ondemand/data/sys/dashboard/batch_connect/dev/[^/"\s]+/output/[^/"\s]+', emu, s)
open(p, "w").write(s)
PY
chmod +x "$EMU/job_script_content.sh"

# resources: reuse the prior job's native args
Q=$(python3 -c 'import json;o=json.load(open("'"$SRC/job_script_options.json"'"));print(o["queue_name"])' 2>/dev/null || echo markov_cpu)
NATIVE=$(python3 -c 'import json;o=json.load(open("'"$SRC/job_script_options.json"'"));print(" ".join("'"'"'"+a+"'"'"'" for a in o.get("native",[])))' 2>/dev/null)
cd "$EMU"
{ echo '#!/bin/bash'; cat job_script_content.sh; } > sbatch_emu.sh
chmod +x sbatch_emu.sh
eval "sbatch -J emu-$APP -A arc_staff -p $Q $NATIVE -o $EMU/output.log sbatch_emu.sh" | tee "$EMU/.jobid"
echo "EMU_DIR=$EMU"
