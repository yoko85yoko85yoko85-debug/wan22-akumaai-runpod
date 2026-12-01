FROM pytorch/pytorch:2.11.0-cuda13.0-cudnn9-runtime
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 TOKENIZERS_PARALLELISM=false
RUN apt-get update && apt-get install -y --no-install-recommends git build-essential curl ffmpeg python3-venv libgl1 libglib2.0-0 && rm -rf /var/lib/apt/lists/*
WORKDIR /opt
ARG COMFY_REV=da8bd08e48deee74d9f6c3bc00aed365b00ec209
ARG VHS_REV=775ae691ecbab6a6d09a2c186f95d130cf8a10d3
RUN git init ComfyUI && cd ComfyUI && git remote add origin https://github.com/Comfy-Org/ComfyUI.git && git fetch --depth 1 origin "$COMFY_REV" && git checkout --detach FETCH_HEAD && rm -rf .git
RUN git init /opt/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite && cd /opt/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite && git remote add origin https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git && git fetch --depth 1 origin "$VHS_REV" && git checkout --detach FETCH_HEAD && rm -rf .git
RUN python -m venv --system-site-packages /opt/wan-venv
ENV PATH="/opt/wan-venv/bin:${PATH}"
RUN python -c "import torch; print('torch=='+torch.__version__)" > /tmp/torch-constraint.txt && python -m pip install -c /tmp/torch-constraint.txt -r /opt/ComfyUI/requirements.txt -r /opt/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/requirements.txt runpod==1.7.9
WORKDIR /app
COPY serverless/handler.py serverless/runtime.py serverless/models.json serverless/workflow_api.json ./
RUN python -c "import runpod, torch; assert torch.version.cuda" && python -m py_compile handler.py runtime.py && python runtime.py --check
ENV COMFY_DIR=/opt/ComfyUI MODEL_ROOT=/models HF_HOME=/models/huggingface
CMD ["python", "-u", "handler.py"]
