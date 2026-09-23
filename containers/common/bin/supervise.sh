#!/bin/bash
# Minimal process supervisor for OOD sessions. Registered children are
# polled; if a critical child exits, the rest are killed and the
# supervisor exits non-zero so the Slurm job ends instead of idling.
#
# Usage:
#   supervise_add <pid> <name> [critical|oneshot]
#       critical (default) — any exit tears the session down.
#       oneshot            — exit 0 = finished OK (dropped from the
#                            watch list); non-zero tears the session down.
#   supervise_wait               — blocks; returns dead child's exit info
SUPERVISE_PIDS=()
SUPERVISE_NAMES=()
SUPERVISE_MODES=()

supervise_add() {
    SUPERVISE_PIDS+=("$1")
    SUPERVISE_NAMES+=("$2")
    SUPERVISE_MODES+=("${3:-critical}")
}

_supervise_teardown() {
    local dead_i="$1" rc="$2" j
    echo "$(date -Is) [supervise] '${SUPERVISE_NAMES[$dead_i]}' (pid ${SUPERVISE_PIDS[$dead_i]}) exited rc=$rc — tearing down session" >&2
    for j in "${!SUPERVISE_PIDS[@]}"; do
        [ "$j" = "$dead_i" ] && continue
        kill "${SUPERVISE_PIDS[$j]}" 2>/dev/null
    done
    sleep 2
    for j in "${!SUPERVISE_PIDS[@]}"; do
        [ "$j" = "$dead_i" ] && continue
        kill -9 "${SUPERVISE_PIDS[$j]}" 2>/dev/null
    done
}

supervise_wait() {
    while true; do
        [ "${#SUPERVISE_PIDS[@]}" -eq 0 ] && return 0
        for i in "${!SUPERVISE_PIDS[@]}"; do
            pid=${SUPERVISE_PIDS[$i]}
            if ! kill -0 "$pid" 2>/dev/null; then
                wait "$pid" 2>/dev/null; rc=$?
                if [ "${SUPERVISE_MODES[$i]}" = oneshot ] && [ "$rc" -eq 0 ]; then
                    echo "$(date -Is) [supervise] '${SUPERVISE_NAMES[$i]}' (pid $pid) finished OK" >&2
                    unset 'SUPERVISE_PIDS[$i]' 'SUPERVISE_NAMES[$i]' 'SUPERVISE_MODES[$i]'
                    SUPERVISE_PIDS=("${SUPERVISE_PIDS[@]}")
                    SUPERVISE_NAMES=("${SUPERVISE_NAMES[@]}")
                    SUPERVISE_MODES=("${SUPERVISE_MODES[@]}")
                    break
                fi
                _supervise_teardown "$i" "$rc"
                return "${rc:-1}"
            fi
        done
        sleep 2
    done
}
