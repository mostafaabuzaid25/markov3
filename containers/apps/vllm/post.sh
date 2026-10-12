rm -rf /opt/envs/{mlflow,ray,tensorboard,streamlit,labelstudio,galaxy,dask,gradio}
# The env's python links point at the BASE image's /opt/py311 — dangling on
# the build host, so they are removed from the source before %files (cp
# cannot stat them) and recreated here where /opt/py311 resolves.
ln -sf /opt/py311/bin/python /opt/envs/vllm/bin/python
ln -sf python /opt/envs/vllm/bin/python3
ln -sf python /opt/envs/vllm/bin/python3.11
# venv scripts carry the scratch build prefix in their shebangs
for f in /opt/envs/vllm/bin/*; do
    head -1 "$f" 2>/dev/null | grep -q '^#!.*vllm-runtime/env' && \
        sed -i '1s|.*|#!/opt/envs/vllm/bin/python|' "$f"
done
/opt/envs/vllm/bin/vllm --version >/dev/null 2>&1 || { echo 'FATAL: vllm env broken after relocate'; exit 1; }
