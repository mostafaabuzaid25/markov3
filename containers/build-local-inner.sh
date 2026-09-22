#!/bin/bash
# Inner pipeline for build-local.slurm.
# Extract: `singularity exec` (setuid starter mounts the image) + tar pipe —
# plain unsquashfs wedges/hardlink-fails on this cluster and plain
# squashfuse_ll can't use /dev/fuse inside Slurm jobs.
# post.sh: `unshare -Ur` + bind-mounts + chroot into rootfs.
# Repack: `unshare -Ur` singularity build (mksquashfs is pure userspace).
set -e
NAME="$1"; BASE="$2"; POST="$3"; TMP_BUILD="$4"
SING="/usr/local/software/singularity/4.3.1/bin/singularity"
cd "$TMP_BUILD"

LOCAL_BASE="$TMP_BUILD/base.sif"
cp "$BASE" "$LOCAL_BASE"
mkdir -p rootfs
"$SING" exec "$LOCAL_BASE" tar -C / --one-file-system -cf - . | \
    tar -xf - -C rootfs || { echo 'FATAL: rootfs extract failed'; exit 1; }
echo '== extracted; running post.sh inside chroot =='
cp "$POST" rootfs/post.sh
chmod +x rootfs/post.sh
cp -L /etc/resolv.conf rootfs/etc/resolv.conf 2>/dev/null || true
unshare -Ur /bin/bash -c "
    set -e
    cd '$TMP_BUILD'
    mount --bind /dev rootfs/dev
    mount --bind /proc rootfs/proc 2>/dev/null || true
    mount --bind /sys  rootfs/sys  2>/dev/null || true
    mount -t tmpfs tmpfs rootfs/run 2>/dev/null || true
    /usr/sbin/chroot rootfs /bin/bash -c '
        export PATH=/usr/local/bin:/usr/bin:/bin:/usr/local/sbin:/usr/sbin:/sbin
        bash /post.sh'
" || { echo 'FATAL: post.sh failed'; exit 1; }
rm -f rootfs/post.sh
echo '== packing SIF =='
unshare -Ur "$SING" build "${NAME}.sif" rootfs || {
    echo 'FATAL: sif pack failed'; exit 1; }
