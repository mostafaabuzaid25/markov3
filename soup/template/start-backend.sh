#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
# torch.compile/triton need a C compiler at runtime
if [ -d /opt/compilers/bin ]; then
    export PATH="/opt/compilers/bin:$PATH"
    export CC=/opt/compilers/bin/x86_64-conda-linux-gnu-cc
    export CXX=/opt/compilers/bin/x86_64-conda-linux-gnu-c++
fi
nvidia-smi 2>/dev/null | head -12 || echo "WARN: no nvidia-smi"
# Bearer token = OOD session password; the Connect URL appends ?token=<pw>
# and app.js lifts it into sessionStorage for all API calls. CWD must be
# writable — soup confines file access to under it (is_under_cwd).
cd "$APP_STORE/workspace"
exec /opt/envs/soup/bin/soup ui \
    --host 127.0.0.1 --port "$BACKEND_PORT" \
    --auth-token "${password:?session password unset}"
