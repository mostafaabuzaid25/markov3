#!/bin/bash
#SBATCH -p markov_cpu -c 1 --mem=4G --time=00:30:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/apps/%x_provision.log"
# Stage an httpd+mod_ssl payload tree on scratch as a normal user.
# rpm payload unpack fails under unshare -Ur on Lustre (cpio ENOTTY), so
# web defs %files-inject this tree instead of running dnf in %post.
set -euo pipefail
P=/scratch/markov3/users/mxa1026/containers/payload/apache
rm -rf "$P"; mkdir -p "$P/rpms" "$P/root"
cd "$P/rpms"
PKGS="httpd httpd-core httpd-filesystem httpd-tools mod_ssl mod_http2 \
      apr apr-util apr-util-openssl apr-util-bdb brotli mailcap"
dnf download -y $PKGS
n=$(ls *.rpm | wc -l); echo "downloaded $n rpms"
[ "$n" -ge 8 ] || { echo "FATAL: too few rpms — check repos"; exit 1; }
for r in *.rpm; do
    rpm2cpio "$r" | ( cd "$P/root" && cpio -idm --quiet ) \
        || echo "WARN: extract failed for $r"
done
test -x "$P/root/usr/sbin/httpd" || { echo "FATAL: no httpd in payload"; exit 1; }
test -f "$P/root/etc/httpd/modules/mod_ssl.so" || \
test -f "$P/root/usr/lib64/httpd/modules/mod_ssl.so" || { echo "FATAL: no mod_ssl"; exit 1; }
echo "-- ldd missing libs:"; ldd "$P/root/usr/sbin/httpd" | grep 'not found' || echo "(none)"
du -sh "$P/root"; echo "payload staged: $P/root"
