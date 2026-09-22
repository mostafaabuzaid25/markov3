#!/bin/bash
# Runs INSIDE `unshare -Urpf`. Prepares minimal dev/proc and chroots into
# the extracted rootfs to run post.sh.
# Args: <workdir> <post.sh-path-inside-rootfs>
set -e
cd "$1"
# tmpfs /dev — real /dev cannot be bind-mounted inside a user namespace
# (devtmpfs is owned by init_user_ns); mknod works on our own tmpfs.
mount -t tmpfs tmpfs rootfs/dev
for spec in "null 1 3 666" "zero 1 5 666" "full 1 7 666" \
            "random 1 8 666" "urandom 1 9 666" "tty 5 0 666"; do
    set -- $spec
    mknod -m "$3" "rootfs/dev/$1" c "$2" "$4" 2>/dev/null || true
done
mount -t proc proc rootfs/proc 2>/dev/null || true
mount -t tmpfs tmpfs rootfs/run 2>/dev/null || true
mount -t tmpfs tmpfs rootfs/tmp 2>/dev/null || true
# /dev/shm — pip/meson builds spawn multiprocessing workers that need POSIX sems
mkdir -p rootfs/dev/shm
mount -t tmpfs tmpfs rootfs/dev/shm 2>/dev/null || true
# rpm can't write file capabilities/xattrs on NFS — and they'd be lost at
# mksquashfs repack anyway — so turn them off for every dnf call.
grep -q '^\[main\]' rootfs/etc/dnf/dnf.conf 2>/dev/null && \
    sed -i '/^\[main\]/a tsflags=nocaps' rootfs/etc/dnf/dnf.conf || \
    printf '[main]\ntsflags=nocaps\n' >> rootfs/etc/dnf/dnf.conf
/usr/sbin/chroot rootfs /bin/bash -c '
    export PATH=/usr/local/bin:/usr/bin:/bin:/usr/local/sbin:/usr/sbin:/sbin
    export HOME=/root
    export TMPDIR=/tmp   # Slurm TMPDIR path does not exist inside chroot
    unset SLURM_JOB_ID SLURM_JOBID 2>/dev/null || true
    bash /post.sh'
