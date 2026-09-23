#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
wd="${STREAMLIT_WORKDIR:-$HOME}"
[ -d "$wd" ] || wd="$HOME"
APP_FILE="$wd/streamlit_app.py"
if [ ! -f "$APP_FILE" ]; then
cat > "$APP_FILE" <<'PY'
import streamlit as st
st.set_page_config(page_title="Streamlit on Markov3")
st.title("Streamlit on Markov3")
st.write("Edit streamlit_app.py in this session's working directory to build your own app.")
n = st.slider("Points", 10, 1000, 200)
import pandas as pd, numpy as np
st.line_chart(pd.DataFrame(np.random.randn(n, 3), columns=["a", "b", "c"]))
PY
fi
exec /opt/envs/streamlit/bin/streamlit run "$APP_FILE" \
    --server.address 127.0.0.1 --server.port "$BACKEND_PORT" \
    --server.headless true --server.fileWatcherType none \
    --server.enableCORS false --server.enableXsrfProtection false \
    --browser.gatherUsageStats false
