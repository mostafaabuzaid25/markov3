#!/bin/bash
# Inner pipeline for build-local.slurm — plain-user steps only.
#   extract: apptainer exec base.sif tar | tar -x   -> $WORK/rootfs (scratch)
#   post+pack: rsync rootfs to node-local $SLURM_TMPDIR (NFS scratch cannot
#              host rpm unpacks: no xattr/mknod/capability semantics),
#              chroot post.sh there, mksquashfs + sif assemble there.
#   artifacts: <name>.sif -> BUILD_ROOT/sif/, rootfs synced back to scratch.
set -e
NAME="$1"; BASE="$2"; POST="$3"; WORK="$4"; APPTAINER="$5"
SING="/usr/local/software/singularity/4.3.1/bin/singularity"
cd "$WORK"

LOCAL_BASE="$WORK/base.sif"
if [ "${RESUME:-0}" = "1" ] && [ -x rootfs/bin/bash ]; then
    echo '== RESUME: rootfs already extracted, skipping extract =='
else
    cp "$BASE" "$LOCAL_BASE"
    mkdir -p rootfs
    set +e
    "$APPTAINER" exec "$LOCAL_BASE" tar --ignore-failed-read -C / \
        --one-file-system -cf - . | tar -xf - -C rootfs
    set -e
    # tar as unprivileged user skips unreadable files (shadow etc.) —
    # verify the tree is complete enough rather than trusting its rc.
    [ -x rootfs/bin/bash ] && [ -d rootfs/usr/lib64 ] || {
        echo 'FATAL: rootfs extract failed'; exit 1; }
fi

# post+pack must run on node-local POSIX fs (xattr/mknod ok in userns)
LOCALWORK="${SLURM_TMPDIR:-/tmp}/localwork-$SLURM_JOB_ID"
mkdir -p "$LOCALWORK"
echo '== staging rootfs to node-local =='
rsync -a --delete rootfs/ "$LOCALWORK/rootfs/" || cp -a rootfs "$LOCALWORK/"
cp "$POST" "$LOCALWORK/rootfs/post.sh"
chmod +x "$LOCALWORK/rootfs/post.sh"
cp -L /etc/resolv.conf "$LOCALWORK/rootfs/etc/resolv.conf" 2>/dev/null || true

echo '== running post.sh inside chroot (node-local) =='
CHROOT_SH="$(dirname "$0")/build-local-chroot.sh"
unshare -Urmpf /bin/bash "$CHROOT_SH" "$LOCALWORK" || {
    echo 'FATAL: post.sh failed'; exit 1; }
rm -f "$LOCALWORK/rootfs/post.sh"

echo '== packing SIF (node-local) =='
cd "$LOCALWORK"
mksquashfs rootfs "${NAME}.sqfs" -all-root -noappend -comp gzip \
    -processors 4 || { echo 'FATAL: mksquashfs failed'; exit 1; }
rm -f "${NAME}.sif"
"$SING" sif new "${NAME}.sif" || exit 1
"$SING" sif add "${NAME}.sif" "${NAME}.sqfs" --datatype 4 --parttype 1 \
    --partfs 1 --partarch 2 --groupid 1 || { echo 'FATAL: sif add failed'; exit 1; }
"$SING" sif setprim 1 "${NAME}.sif" || { echo 'FATAL: setprim failed'; exit 1; }
mv -f "${NAME}.sif" "$WORK/${NAME}.sif"
echo '== sync modified rootfs back to scratch (resume-able) =='
rsync -a --delete "$LOCALWORK/rootfs/" "$WORK/rootfs/" 2>/dev/null || true
cd "$WORK"
rm -rf "$LOCALWORK" || true
