#!/bin/bash
#SBATCH -p markov_cpu -c 4 --mem=8G --time=02:00:00 -J verify-sifs
#SBATCH -o /home/mxa1026/ondemand/dev/markov3/containers/apps/verify-sifs.out
# Verify every app SIF: exists, execs, common layer present+fresh, web bits.
SIF=/scratch/markov3/users/mxa1026/containers/sif
APPT=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
cd /home/mxa1026/ondemand/dev/markov3/containers/apps
pass=0; fail=0; declare -a failed
for d in */; do
    app=${d%/}; img="$SIF/$app.sif"
    [ -f "$img" ] || { echo "MISSING  $app  (no sif)"; fail=$((fail+1)); failed+=("$app:no-sif"); continue; }
    out=$("$APPT" exec "$img" bash -c '
        set -e
        test -f /opt/ood/proxy.py
        test -f /opt/ood/bin/start-web.sh
        test -f /opt/ood/bin/supervise.sh
        test -f /opt/ood/bin/gen-cert.sh
        test -f /opt/ood/apache/httpd.conf.template
        test -f /opt/ood/loading/index.html
        test -f /etc/markov3/bashrc
        grep -q oneshot /opt/ood/bin/supervise.sh   # common-layer freshness
        grep -q "Connection.*close" /opt/ood/proxy.py
        grep -q "RUN@@/loading\|@@RUN@@/loading" /opt/ood/apache/httpd.conf.template
        grep -q 'REQUEST_URI.*__ood_ready' /opt/ood/apache/httpd.conf.template  # ready-endpoint stays local post-ready
        command -v bash openssl curl hostname >/dev/null
        echo OK' 2>&1)
    rc=$?
    if [ $rc -ne 0 ]; then echo "FAIL     $app  common-layer: $(echo "$out" | tail -1)"; fail=$((fail+1)); failed+=("$app:common"); continue; fi
    # web apps additionally need httpd+mod_ssl+backend
    if grep -q 'Type web' "$d/$app.def" 2>/dev/null; then
        out=$("$APPT" exec "$img" bash -c '
            command -v httpd >/dev/null || command -v /usr/sbin/httpd >/dev/null
            test -f /etc/httpd/modules/mod_ssl.so
            test -x /opt/app/start-backend.sh
            echo OK' 2>&1)
        rc=$?
        if [ $rc -ne 0 ]; then echo "FAIL     $app  web-bits: $(echo "$out" | tail -1)"; fail=$((fail+1)); failed+=("$app:web"); continue; fi
    fi
    sz=$(du -sh "$img" 2>/dev/null | cut -f1)
    echo "PASS     $app  ($sz)"
    pass=$((pass+1))
done
echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ] || printf 'failed: %s\n' "${failed[@]}"
