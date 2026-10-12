#!/bin/bash
# post.sh for pluto.sif (base: pluto.sif) — repairs the registry: julia's
# bundled p7zip 16.02 lacks zstd, so General.tar.zst is unreadable.
# Convert it to the extracted-directory registry form instead.
set -x
dnf -y install -q zstd && dnf clean all
export JULIA_DEPOT_PATH=/opt/pluto-depot
cd /opt/pluto-depot/registries
# fetch fresh registry if missing/incomplete
[ -s General.tar.zst ] || {
    rm -rf General General.tar.zst General.toml
    /opt/pluto/bin/julia -e 'using Pkg; Pkg.Registry.add("General")' || {
        echo "FATAL: registry fetch failed"; exit 1; }
}
# expand the zstd tarball into directory form (julia accepts both)
mkdir -p General.tmp
zstd -dc General.tar.zst | tar -x -C General.tmp || {
    echo "FATAL: registry decompress failed"; exit 1; }
mv General.tmp/General General 2>/dev/null || mv General.tmp/* General
rmdir General.tmp 2>/dev/null
rm -f General.tar.zst
# verify Pluto fully initializes against the dir-form registry
/opt/pluto/bin/julia -e 'using Pluto; println(Pluto.VERSION)' || {
    echo "FATAL: Pluto still broken"; exit 1; }
