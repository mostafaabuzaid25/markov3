#!/bin/bash
# emu-batch.sh <app>... — launch emu sessions for each app, wait, collect
# evidence, then cancel only the jobs we launched.
set -u
EMU_ROOT=/scratch/markov3/users/mxa1026/emu-sessions
DRIVER=/home/mxa1026/ondemand/dev/markov3/containers/emu
for APP in "$@"; do
    ( "$DRIVER/emu-run.sh" "$APP" > "$EMU_ROOT/.last-$APP" 2>&1; ) &
done
wait
sleep "${EMU_WAIT:-150}"
for APP in "$@"; do
    DIR=$(grep -o 'EMU_DIR=.*' "$EMU_ROOT/.last-$APP" 2>/dev/null | cut -d= -f2)
    [ -n "$DIR" ] && "$DRIVER/emu-collect.sh" "$DIR"
done
# cleanup: cancel only the jobs this batch recorded
for APP in "$@"; do
    DIR=$(grep -o 'EMU_DIR=.*' "$EMU_ROOT/.last-$APP" 2>/dev/null | cut -d= -f2)
    [ -n "$DIR" ] && [ -f "$DIR/.jobid" ] || continue
    JID=$(grep -o '[0-9]*' "$DIR/.jobid" | tail -1)
    [ -n "$JID" ] && scancel "$JID" 2>/dev/null && echo "cancelled emu job $JID ($APP)"
done
