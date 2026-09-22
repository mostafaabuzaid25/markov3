#!/usr/bin/env bash
# Regenerate manifest + image metadata under BUILD_ROOT (STARTUP-PERF test).
set -u
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
SIFD="$BUILD_ROOT/sif"
OUT="$SIFD/manifest.tsv"
REPO="/home/mxa1026/ondemand/dev/markov3"
APPTAINER="/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer"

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
  [rhel9-xfce]="ansys_workbench mathematica matlab chimerax cops"
  [rhel9-ollama]="openwebui"
  [fedora42-xfce]="chatoss"
  [bc_jupyter]="jupyter"
  [bc_rstudio]="rstudio"
  [rhel9-gnome]="desktop"
)

printf 'app\tsif\tsif_size\tsha256\tbase_image\tbuild_date\tdependency_method\tgpu\tood_submit_file\tsmoke_test\tnotes\n' > "$OUT"

for name in "${!APPS[@]}"; do
    sif="$SIFD/$name.sif"
    [ -f "$sif" ] || continue
    size=$(du -h "$sif" | cut -f1)
    sha=$([ -f "$sif.sha256" ] && cut -d' ' -f1 "$sif.sha256" || sha256sum "$sif" | cut -d' ' -f1)
    bdate=$(stat -c %y "$sif" | cut -d. -f1)
    base=$(grep -m1 '^From:' "$REPO/containers/$name/$name.def" 2>/dev/null | awk '{print $2}')
    for app in ${APPS[$name]}; do
        gpu=no
        # GPU-only = form offers markov_gpu but no markov_cpu option
        if grep -qs "markov_gpu" "$REPO/$app"/form.yml* 2>/dev/null && \
           ! grep -qs "markov_cpu" "$REPO/$app"/form.yml* 2>/dev/null; then
            gpu=yes
        fi
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$app" "$name.sif" "$size" "$sha" "${base:-?}" "$bdate" \
            "baked-in-image" "$gpu" "$app/submit.yml.erb" "" "" >> "$OUT"
    done
done
echo "wrote $OUT"; column -t -s$'\t' "$OUT" | head -45
