#!/bin/bash
# emu-collect.sh <emu_dir> — summarize an emulated session: job state,
# readiness evidence, first concrete error. Prints one report block.
EMU="${1:?usage: emu-collect.sh <emu_dir>}"
JOB=$(sacct -n -o JobID -X --name="$(basename "$EMU" | cut -d- -f1)" 2>/dev/null | head -1)
# find the emu job id we recorded
JID=$(grep -o '[0-9]*' "$EMU/.jobid" 2>/dev/null | tail -1)
APP=$(basename "$EMU" | cut -d- -f1)
echo "===== $APP  ($EMU)"
echo "job=$JID"
[ -n "$JID" ] && sacct -j "$JID" -n -o State,ExitCode,Elapsed,NodeList -X | sed 's/^/  /'
echo "--- timing.tsv"; grep -h . "$EMU/timing.tsv" 2>/dev/null | sed 's/^/  /' || echo "  (none)"
echo "--- ready markers"; grep -niE 'ready|listening|started successfully' "$EMU/output.log" 2>/dev/null | tail -6 | sed 's/^/  /'
echo "--- first errors"; grep -niE 'error|fail|not found|no such|denied|unbound|cannot|exception|traceback' "$EMU/output.log" 2>/dev/null | grep -viE 'errorlog|error_log|if.*err' | head -8 | sed 's/^/  /'
echo "--- tail"; tail -5 "$EMU/output.log" 2>/dev/null | sed 's/^/  /'
