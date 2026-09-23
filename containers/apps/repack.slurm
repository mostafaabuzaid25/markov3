#!/bin/bash
# repack.slurm — rebuild a corrupt/damaged base SIF as a clean gzip squashfs.
#
# Two defects this fixes:
#   1. Source images compressed with zstd are unreadable by the deployed
#      apptainer ("unknown compression algorithm value 6") -> repack gzip.
#   2. `unsquashfs -ignore-errors` preserves phantom nlink>1 inode metadata
#      from corrupt sources; mksquashfs then writes dangling hardlink entries
#      and any CHILD build that re-extracts the image dies with
#      "create_inode: failed to create hardlink". Fix: after extraction,
#      replace every hardlinked file with an independent copy.
#
# Everything runs as a plain user on scratch — NO `unshare -Ur`
# (userns+Lustre hangs: ~zero CPU progress). Device nodes are skipped;
# apptainer binds /dev at runtime so they are not needed.
#
# Usage: sbatch repack.slurm
#SBATCH -A arc_staff
#SBATCH -p markov_cpu
#SBATCH -N 1
#SBATCH -c 4
#SBATCH --mem=8g
#SBATCH -t 8:00:00
#SBATCH -J repack5
#SBATCH -o repack5.out
#SBATCH -x classc022t,classc028t
set -uo pipefail

APPT=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
SIFDIR=/scratch/markov3/users/mxa1026/containers/sif
# Extraction+packing run node-local — a 56k-file tree on Lustre crawls at
# ~15 files/min (metadata ops). Only the final .sif artifact is written to
# scratch, which is what "workspaces on scratch" is about.
WORK="${TMPDIR:-/tmp}/repack"
mkdir -p "$WORK"

repack() {
    local src="$1" dst="$2"
    local root="$WORK/$src.root" out="$SIFDIR/$dst"

    # squashfs partition offset inside the SIF (from `apptainer sif list`)
    local off
    off=$($APPT sif list "$SIFDIR/$src" 2>/dev/null \
        | awk -F'|' '/FS \(Squashfs/ {gsub(/ /,"",$4); split($4,a,"-"); print a[1]}')
    [ -n "$off" ] || { echo "FATAL: no squashfs partition in $src" >&2; return 1; }
    echo "== repack $src (sqfs@$off) -> $dst  $(date -Is)"

    rm -rf "$root"
    # -processors 1: parallel unsquashfs deadlocks on the corrupt source's
    # phantom hardlink (stalls dead ~10% in, every node). Single-threaded
    # ordering sidesteps the race and is still fast on local ext4.
    unsquashfs -o "$off" -d "$root" -ignore-errors -processors 1 "$SIFDIR/$src" \
        || echo "  (unsquashfs reported errors - continuing, source is damaged)"

    # writable everywhere so we can replace files in place
    chmod -R u+w "$root" 2>/dev/null || true

    # break every hardlink: replace each linked path with an independent copy
    echo "== breaking hardlinks  $(date -Is)"
    local n=0 f tmp
    while IFS= read -r -d '' f; do
        tmp="${f}.hlcopy.$$"
        if cp --preserve=all "$f" "$tmp" 2>/dev/null && mv -f "$tmp" "$f" 2>/dev/null; then
            n=$((n+1))
        else
            rm -f "$tmp"; echo "  WARN: could not break hardlink $f" >&2
        fi
    done < <(find "$root" -type f -links +1 -print0)
    echo "  broke $n hardlinks"

    # sanity: no phantom links may remain
    local left
    left=$(find "$root" -type f -links +1 | wc -l)
    [ "$left" -eq 0 ] || echo "  WARN: $left hardlinked files remain" >&2

    echo "== mksquashfs gzip  $(date -Is)"
    rm -f "$out" "$out.new"
    mksquashfs "$root" "$out.new" -comp gzip -noappend -quiet \
        || { echo "FATAL: mksquashfs $src" >&2; return 1; }

    # verify 1: apptainer can mount/exec it
    $APPT exec "$out.new" /bin/true || { echo "FATAL: apptainer exec $dst" >&2; return 1; }

    # verify 2: full re-extraction must not hit dangling hardlinks
    rm -rf "$WORK/$src.verify"
    unsquashfs -d "$WORK/$src.verify" "$out.new" 2>&1 \
        | grep -i 'hardlink\|FATAL' && { echo "FATAL: $dst still has bad hardlinks" >&2; return 1; }
    rm -rf "$WORK/$src.verify"

    mv -f "$out.new" "$out"
    chmod 644 "$out" 2>/dev/null || true
    rm -rf "$root"
    echo "== done $dst  $(date -Is)"
}

repack rhel9-gnome.sif  rhel9-gnome-fixed.sif
repack bc_rstudio.sif   bc_rstudio-fixed.sif
# rhel9-xfce: same phantom-hardlink corruption — kills child builds that
# re-extract it (bc_paraview died at create_inode twice). Source lives in
# /usr/local/ha/containers; copy it into SIFDIR first if absent.
if [ ! -f "$SIFDIR/rhel9-xfce.sif" ]; then
    cp /usr/local/ha/containers/rhel9-xfce.sif "$SIFDIR/rhel9-xfce.sif"
fi
repack rhel9-xfce.sif   rhel9-xfce-fixed.sif
echo "== repack complete $(date -Is)"
