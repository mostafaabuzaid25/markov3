#!/usr/bin/env bash
# Aggregates image metadata + bench timings into manifest.tsv fields.
# Usage: gen-report.sh  (reads BUILD_ROOT, writes manifest.tsv)
set -u
BUILD_ROOT=/scratch/markov3/users/mxa1026/containers
SIFD="$BUILD_ROOT/sif"
APPTAINER_VER="1.3.0-1.el7"

# app -> image (shared map)
declare -A IMG=(
[ansys_workbench]=rhel9-xfce.sif [cellprofiler]=imaging.sif [chatoss]=fedora42-xfce.sif
[chimerax]=rhel9-xfce.sif [codeserver]=codeserver.sif [cops]=rhel9-xfce.sif
[dask]=datasci.sif [desktop]=rhel9-xfce.sif [esquisse]=rshiny.sif
[example_shiny]=rshiny.sif [fiji]=imaging.sif [galaxy]=datasci.sif
[gradio]=datasci.sif [idep]=rshiny.sif [isee]=rshiny.sif
[jupyter]=bc_jupyter.sif [label-studio]=datasci.sif [mathematica]=rhel9-xfce.sif
[matlab]=rhel9-xfce.sif [mlflow]=datasci.sif [napari]=imaging.sif
[openwebui]=rhel9-ollama.sif [paraview]=paraview.sif [pavian]=rshiny.sif
[pluto]=pluto.sif [qgis]=imaging.sif [radiant]=rshiny.sif [ray]=datasci.sif
[relion]=relion-test.sif [rstudio]=bc_rstudio.sif [shinygo]=rshiny.sif
[shinyheatmaply]=rshiny.sif [shinymethyl]=rshiny.sif [spark]=spark.sif
[start]=rshiny.sif [streamlit]=datasci.sif [tensorboard]=datasci.sif
[vllm]=vllm.sif )

GPU_APPS=" codeserver openwebui chatoss vllm relion "

spin_stats(){ # $1=image-name-key -> "cold,warm1,warm2,median" seconds (T4-T0)
    local d="$BUILD_ROOT/logs/$1/spin" vals=() v
    [ -d "$d" ] || { echo ",,,,"; return; }
    for f in $(ls -t "$d"/*.tsv 2>/dev/null | head -3 | tac); do
        local t0 t4
        t0=$(awk '/T0/{print $2}' "$f"); t4=$(awk '/T4/{print $2}' "$f")
        [ -n "$t0" ] && [ -n "$t4" ] && vals+=( $(( (t4-t0)/1000 )) )
    done
    [ ${#vals[@]} -eq 0 ] && { echo ",,,,"; return; }
    local med; med=$(printf '%s\n' "${vals[@]}" | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
    echo "$(printf '%s,' "${vals[@]}" | sed 's/,$//'),$med"
}

printf 'APP\tIMAGE\tSIZE\tSHA256\tSPINS(cold,w1,w2)\tMEDIAN\n' > "$BUILD_ROOT/manifest.tsv"
for app in $(echo "${!IMG[@]}" | tr ' ' '\n' | sort); do
    img="${IMG[$app]}"
    sz=""; sha=""
    if [ -f "$SIFD/$img" ]; then
        sz=$(stat -c%s "$SIFD/$img")
        sha=$(cut -d' ' -f1 "$SIFD/$img.sha256" 2>/dev/null | cut -c1-16)
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$app" "$img" "$sz" "$sha" "$(spin_stats "${img%.sif}")" >> "$BUILD_ROOT/manifest.tsv"
done
echo "wrote $BUILD_ROOT/manifest.tsv"
