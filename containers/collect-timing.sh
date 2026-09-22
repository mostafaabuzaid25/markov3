#!/usr/bin/env bash
# Collect STARTUP-PERF timings from OOD session dirs.
# Each converted app writes timing.tsv (T0..T4) into its session dir.
# Queue wait comes from sacct.
#
# Usage: collect-timing.sh [session_root]
set -u
ROOT="${1:-$HOME/ondemand/data/sys/dashboard/batch_connect/dev/markov3/output}"

printf 'session\tjob\tqueue_wait_s\tT0_to_T1_ms\tcontainer_ms\tapp_ms\tspin_ms\tstatus\n'

for d in "$ROOT"/*/; do
    tsv="$d/timing.tsv"
    [ -f "$tsv" ] || continue
    sess=$(basename "$d")
    jobid=$(grep -oE 'Submitted batch job [0-9]+' "$d/output.log" 2>/dev/null | awk '{print $4}' | head -1)

    declare -A T=()
    while IFS=$'\t' read -r k v; do T[$k]="$v"; done < "$tsv"

    q=""
    if [ -n "${jobid:-}" ]; then
        q=$(sacct -j "$jobid" --format=Submit,Start -n -P 2>/dev/null | \
            awk -F'|' '{s=$1; t=$2;
                c="date -d \""s"\" +%s"; c|getline ss; close(c);
                c="date -d \""t"\" +%s"; c|getline st; close(c); print st-ss}' | head -1)
    fi

    d2() { [ -n "${T[$2]:-}" ] && [ -n "${T[$1]:-}" ] && echo $(( ${T[$2]} - ${T[$1]} )) || echo ""; }
    st=$([ -n "${T[T4_ready]:-}" ] && echo ready || ([ -n "${T[T4_timeout]:-}" ] && echo timeout || echo partial))
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$sess" "${jobid:-?}" "${q:-?}" \
        "$(d2 T0_wrapper_start T1_singularity_invoke)" \
        "$(d2 T1_singularity_invoke T2_container_start)" \
        "$(d2 T3_app_launch T4_ready)" \
        "$(d2 T0_wrapper_start T4_ready)" \
        "$st"
done
