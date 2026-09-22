#!/usr/bin/env bash
# Regenerate manifest.tsv for the STARTUP-PERF test SIF dir.
# Columns per docs/SIF_STARTUP_TEST.md.
set -u
TESTDIR="/scratch/markov3/users/mxa1026/containers"
OUT="$TESTDIR/manifest.tsv"
REPO="/home/mxa1026/ondemand/dev/markov3"

declare -A APPS=(
  [rshiny]="radiant esquisse pavian shinyheatmaply shinymethyl isee idep shinygo start example_shiny"
  [datasci]="mlflow gradio streamlit label-studio dask ray tensorboard galaxy"
  [imaging]="napari fiji qgis cellprofiler"
  [paraview]="paraview"
  [spark]="spark"
  [pluto]="pluto"
  [vllm]="vllm"
  [codeserver]="codeserver"
  [relion-test]="relion"
)

printf 'app\tsif\tsif_size\tsha256\tbase_image\tapp_version\truntime_version\tbuild_date\tdependency_method\tgpu\tood_submit_file\told_image\tnew_test_image\tsmoke_test\tcold_start_seconds\twarm_start_seconds\tready_check\tnotes\n' > "$OUT"

for name in "${!APPS[@]}"; do
    sif="$TESTDIR/$name.sif"
    [ -f "$sif" ] || continue
    size=$(du -h "$sif" | cut -f1)
    sha=$([ -f "$sif.sha256" ] && cut -d' ' -f1 "$sif.sha256" || sha256sum "$sif" | cut -d' ' -f1)
    bdate=$(stat -c %y "$sif" | cut -d. -f1)
    base=$(grep -m1 '^From:' "$REPO/containers/$name/$name.def" 2>/dev/null | awk '{print $2}')
    for app in ${APPS[$name]}; do
        old=$(grep -m1 -oE '/usr/local/ha/containers/[a-z0-9._-]+\.sif' \
              "$REPO/$app/submit.yml.erb" 2>/dev/null || git -C "$REPO" show HEAD:"$app/submit.yml.erb" 2>/dev/null | grep -m1 -oE '/usr/local/ha/containers/[^"]+')
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$app" "$name.sif" "$size" "$sha" "${base:-?}" "" "" "$bdate" \
            "baked-in-image" "no" "$app/submit.yml.erb" "${old:-?}" \
            "$sif" "" "" "" "" >> "$OUT"
    done
done
echo "wrote $OUT"; column -t -s$'\t' "$OUT" | head -40
