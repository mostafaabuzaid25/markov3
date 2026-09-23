rm -rf /opt/envs/{mlflow,ray,tensorboard,streamlit,labelstudio,galaxy,dask,gradio}
# venv scripts carry the scratch build prefix in their shebangs
for f in /opt/envs/vllm/bin/*; do
    head -1 "$f" 2>/dev/null | grep -q '^#!.*vllm-runtime/env' && \
        sed -i '1s|.*|#!/opt/envs/vllm/bin/python|' "$f"
done
/opt/envs/vllm/bin/vllm --version >/dev/null 2>&1 || { echo 'FATAL: vllm env broken after relocate'; exit 1; }
