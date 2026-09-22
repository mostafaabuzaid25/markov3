#!/usr/bin/env bash
# Collect STARTUP-PERF timings.
# Sources:
#   1. bench runs:   $BUILD_ROOT/logs/<app>/spin/*.tsv  (apptainer bench harness)
#   2. OOD sessions: ~/ondemand/data/.../output/*/timing.tsv (real launches)
# Queue wait comes from sacct. All times in ms unless _s suffix.
set -u
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
ROOT="${1:-$HOME/ondemand/data/sys/dashboard/batch_connect/dev/markov3/output}"

emit(){ # file app jobid
    local tsv="$1" app="$2" jobid="$3"
    declare -A T=()
    while IFS=$'\t' read -r k v; do T[$k]="$v"; done < "$tsv"
    local q=""
    if [ -n "$jobid" ] && [ "$jobid" != "?" ]; then
        q=$(sacct -j "$jobid" --format=Submit,Start -n -P 2>/dev/null | \
            awk -F'|' '{s=$1; t=$2;
                c="date -d \""s"\" +%s"; c|getline ss; close(c);
                c="date -d \""t"\" +%s"; c|getline st; close(c); print st-ss}' | head -1)
    fi
    d2(){ [ -n "${T[$2]:-}" ] && [ -n "${T[$1]:-}" ] && echo $(( ${T[$2]} - ${T[$1]} )) || echo ""; }
    local st=$([ -n "${T[T4_ready]:-}" ] && echo ready || ([ -n "${T[T4_timeout]:-}" ] && echo timeout || echo partial))
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$app" "$(basename $tsv)" "${jobid:-?}" \
        "${q:-?}" "$(d2 T0_wrapper_start T1_singularity_invoke)" \
        "$(d2 T1_singularity_invoke T2_container_start)" \
        "$(d2 T3_app_launch T4_ready)" "$(d2 T0_wrapper_start T4_ready)" "$st"
}

printf 'app\tsession\tjob\tqueue_wait_s\tT0_to_T1_ms\tcontainer_ms\tapp_ms\tspin_ms\tstatus\n'

# bench runs — <app> encoded in directory name
for d in "$BUILD_ROOT"/logs/*/spin; do
    app=$(basename "$(dirname "$d")")
    for tsv in "$d"/*.tsv; do
        [ -f "$tsv" ] || continue
        jobid=$(grep -oE 'JOB_ID=[0-9]+' "${tsv%.tsv}.log" 2>/dev/null | cut -d= -f2 | head -1)
        emit "$tsv" "$app" "${jobid:-?}"
    done
done

# real OOD sessions
for d in "$ROOT"/*/; do
    tsv="$d/timing.tsv"
    [ -f "$tsv" ] || continue
    sess=$(basename "$d")
    app=$(grep -oE 'dev/markov3/([^/]+)' "$d/job_script_content.sh" 2>/dev/null | tail -1 | cut -d/ -f3)
    jobid=$(grep -oE 'Submitted batch job [0-9]+' "$d/output.log" 2>/dev/null | awk '{print $4}' | head -1)
    emit "$tsv" "${app:-ood}" "${jobid:-?}"
done
