#!/usr/bin/env bash
# Wan 2.2 Akumaai I2V kit, v4 (I2V-only).
# v4 removes the V2V undress part (workflow + undress LoRA) — V2V lives
# in its own dedicated kit (wan22-v2v-runpod). This script is I2V only.
# v3 added: MP-sized I2V workflow (161f/24fps default), restart script for the
# RunPod 8188 auth-proxy conflict, and the iGoon Front Doggystyle LOW fix
# (HF URL now has _I2V_; Front symlinks point at the downloaded filenames).
# I2V: rebuilds the setup found in the 4 videos shared 2026-11-27
# (base wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H/L, 720x400, 53 frames,
# 10fps, steps 4, CFG 1.0, euler/simple, shift 2.0, seed 321652652).
# Total download ~38 GB. Needs 24GB GPU, 150GB disk recommended.
# Usage: curl -fL --retry 3 https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/wan22-akumaai-runpod/main/install.sh -o /tmp/install-wan22-akumaai.sh && bash /tmp/install-wan22-akumaai.sh
#   Optional: WAN22_DIR=/opt/wan22-akumaai WAN22_PORT=8188 WAN22_NO_START=1 CIVITAI_TOKEN=xxx bash /tmp/install-wan22-akumaai.sh
# Workflow JSONs are fetched from the same repo (they are published with install.sh).
set -euo pipefail
unset PIP_CONSTRAINT PIP_BUILD_CONSTRAINT PIP_EXTRA_INDEX_URL PIP_INDEX_URL PYTHONPATH
export PIP_NO_CACHE_DIR=1 PYTHONUNBUFFERED=1
WAN22_DIR="${WAN22_DIR:-/opt/wan22-akumaai}"
WAN22_PORT="${WAN22_PORT:-8188}"
WAN22_NO_START="${WAN22_NO_START:-0}"
CIVITAI_TOKEN="${CIVITAI_TOKEN:-}"
REPO_RAW="${REPO_RAW:-https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/wan22-akumaai-runpod/main}"
if [[ "${1:-}" == "--help" ]]; then
  echo 'Usage: bash install-wan22-akumaai.sh; optional WAN22_DIR=/opt/wan22-akumaai WAN22_PORT=8188 WAN22_NO_START=1 CIVITAI_TOKEN=xxx'
  echo 'Requires Linux x86_64, root, Python 3.11-3.13, NVIDIA 24GB+, CUDA 13-compatible driver, at least 70GB free (150GB disk recommended).'
  echo 'Port 8188 is shared with the 10Eros install; the two cannot run at the same time on the same port. Use WAN22_PORT=8189 if 10Eros is running.'
  exit 0
fi
[[ $(id -u) == 0 ]] || { echo 'Run in the Pod Jupyter Terminal as root (or sudo bash this script).'; exit 1; }
command -v python3 >/dev/null || { echo 'Select a PyTorch/ComfyUI Pod template with Python 3.11-3.13.'; exit 1; }
command -v nvidia-smi >/dev/null || { echo 'NVIDIA GPU was not detected; do not use a CPU Pod.'; exit 1; }
export WAN22_DIR WAN22_PORT WAN22_NO_START
python3 - <<'PREFLIGHT'
import os,pathlib,shutil,subprocess,sys,platform,re
if not (3,11)<=sys.version_info[:2]<=(3,13): raise SystemExit('Python 3.11-3.13 is required. Existing Jupyter Python is not modified.')
if platform.system()!='Linux' or platform.machine() not in ('x86_64','amd64'): raise SystemExit('Linux x86_64 Pod is required.')
if not shutil.which('apt-get'): raise SystemExit('Use a Debian/Ubuntu based PyTorch Pod template.')
if not os.environ['WAN22_PORT'].isdigit() or not 1024<=int(os.environ['WAN22_PORT'])<=65535: raise SystemExit('WAN22_PORT must be 1024-65535.')
text=subprocess.check_output(['nvidia-smi'],text=True)
m=re.search(r'CUDA Version:\s*(\d+)\.(\d+)',text)
if not m or int(m[1])<13: raise SystemExit('This host driver does not report CUDA 13 support. Choose a GPU host/template supporting CUDA 13; no host driver will be changed by this script.')
root=pathlib.Path(os.environ['WAN22_DIR']).resolve()
if root in (pathlib.Path('/'),pathlib.Path('/opt'),pathlib.Path('/workspace'),pathlib.Path('/root')): raise SystemExit('Use a dedicated installation directory, not a system root.')
if root.exists() and any(root.iterdir()) and not (root/'.wan22-akumaai-managed').exists(): raise SystemExit('Installation directory already contains unmanaged files; choose a different WAN22_DIR.')
root.mkdir(parents=True,exist_ok=True)
if shutil.disk_usage(root).free<70*1024**3 and not (root/'.wan22-akumaai-managed').exists(): raise SystemExit('At least 70 GiB free is required (150GB container disk recommended).')
(root/'.wan22-akumaai-managed').touch()
print('Install location:',root,'; free GiB:',round(shutil.disk_usage(root).free/1024**3,1))
PREFLIGHT
mkdir -p "$WAN22_DIR/tmp" "$WAN22_DIR/cache/hf"
export WAN22_DIR WAN22_PORT WAN22_NO_START HF_HOME="$WAN22_DIR/cache/hf" TMPDIR="$WAN22_DIR/tmp"
exec 9>"$WAN22_DIR/install.lock"
flock -n 9 || { echo 'Another Wan22 install is already running.'; exit 1; }
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git ffmpeg python3-venv build-essential libgomp1 curl
if [[ ! -x "$WAN22_DIR/venv/bin/python" ]]; then python3 -m venv "$WAN22_DIR/venv"; fi
PYTHON="$WAN22_DIR/venv/bin/python"
if [[ ! -d "$WAN22_DIR/ComfyUI/.git" ]]; then
  git init "$WAN22_DIR/ComfyUI"
  git -C "$WAN22_DIR/ComfyUI" remote add origin https://github.com/Comfy-Org/ComfyUI.git
fi
COMFY_REV=da8bd08e48deee74d9f6c3bc00aed365b00ec209
if [[ $(git -C "$WAN22_DIR/ComfyUI" rev-parse HEAD 2>/dev/null || true) != "$COMFY_REV" ]]; then
  if [[ -n $(git -C "$WAN22_DIR/ComfyUI" status --porcelain --untracked-files=no) ]]; then echo 'ComfyUI has tracked local edits; not overwriting them.'; exit 1; fi
  git -C "$WAN22_DIR/ComfyUI" fetch --depth 1 origin "$COMFY_REV"
  git -C "$WAN22_DIR/ComfyUI" checkout --detach "$COMFY_REV"
fi
"$PYTHON" -m pip install --upgrade pip
"$PYTHON" -m pip install --index-url https://download.pytorch.org/whl/cu130 torch==2.11.0 torchvision==0.26.0
printf '%s\n' 'torch==2.11.0' 'torchvision==0.26.0' > "$WAN22_DIR/torch-constraints.txt"
"$PYTHON" -m pip install -c "$WAN22_DIR/torch-constraints.txt" -r "$WAN22_DIR/ComfyUI/requirements.txt" huggingface-hub==0.36.0
# VideoHelperSuite provides VHS_VideoCombine and VHS_LoadVideo. Required for I2V.
if [[ ! -d "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/.git" ]]; then
  git clone --depth 1 https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite"
fi
if [[ -f "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/requirements.txt" ]]; then
  "$PYTHON" -m pip install -c "$WAN22_DIR/torch-constraints.txt" -r "$WAN22_DIR/ComfyUI/custom_nodes/ComfyUI-VideoHelperSuite/requirements.txt" || echo 'WARNING: VideoHelperSuite requirements failed; ComfyUI may still start, check VHS nodes on launch.'
fi
"$PYTHON" - <<'CHECKGPU'
import torch
if not torch.cuda.is_available(): raise SystemExit('CUDA initialization failed; models have NOT been downloaded.')
p=torch.cuda.get_device_properties(0)
if p.total_memory<22*1024**3: raise SystemExit('Use a 24GB-class GPU or larger for Wan 2.2 I2V 14B FP8.')
print('GPU:',p.name,'VRAM GiB:',round(p.total_memory/1024**3,2),'torch:',torch.__version__)
CHECKGPU
COMFY="$WAN22_DIR/ComfyUI"
mkdir -p "$COMFY/models/diffusion_models" "$COMFY/models/loras" "$COMFY/models/text_encoders" "$COMFY/models/vae" "$COMFY/models/clip_vision" "$COMFY/input" "$COMFY/user/default/workflows"
dl() {
  local url="$1" dest="$2" min_bytes="${3:-1000000}"
  mkdir -p "$(dirname "$dest")"
  if [[ -f "$dest" ]] && [[ $(stat -c%s "$dest") -ge "$min_bytes" ]]; then echo "Reuse: $dest"; return 0; fi
  echo "Downloading: $dest"
  echo "  from: $url"
  curl -fL --retry 3 --retry-delay 5 -C - -o "$dest.tmp" -- "$url"
  mv -f "$dest.tmp" "$dest"
  local sz; sz=$(stat -c%s "$dest")
  if [[ "$sz" -lt "$min_bytes" ]]; then echo "ERROR: download too small ($sz bytes): $dest from $url"; exit 1; fi
  echo "  OK: $sz bytes"
}
# --- Base model: Civitai 2053259, NSFW FAST MOVE V2 FP8 H/L, version 2477539 / 2477548 ---
CIVI_Q=""
if [[ -n "$CIVITAI_TOKEN" ]]; then CIVI_Q="?token=$CIVITAI_TOKEN"; fi
dl "https://civitai.com/api/download/models/2477539${CIVI_Q}" "$COMFY/models/diffusion_models/wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H.safetensors" 10000000000
dl "https://civitai.com/api/download/models/2477548${CIVI_Q}" "$COMFY/models/diffusion_models/wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8L.safetensors" 10000000000
# --- Text encoder / VAE (Comfy-Org Wan-2.2 repackaged) ---
dl "https://huggingface.co/Comfy-Org/Wan-2.2/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" "$COMFY/models/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" 5000000000
dl "https://huggingface.co/Comfy-Org/Wan-2.2/resolve/main/split_files/vae/wan_2.1_vae.safetensors" "$COMFY/models/vae/wan_2.1_vae.safetensors" 200000000
# --- CLIP Vision (exact workflow filename clip-vision_vit-h.safetensors) ---
dl "https://huggingface.co/Jeoasd12/clip-vision_vit-h/resolve/main/clip-vision_vit-h.safetensors" "$COMFY/models/clip_vision/clip-vision_vit-h.safetensors" 500000000
# --- Speed LoRA (sharkai / gumix I2V variants, shift 8.0) ---
dl "https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/Lightx2v/lightx2v_I2V_14B_480p_cfg_step_distill_rank128_bf16.safetensors" "$COMFY/models/loras/lightx2v_I2V_14B_480p_cfg_step_distill_rank128_bf16.safetensors" 1000000000
# --- iGoon Blink LoRAs, all 0.1 in the akumaai I2V workflow (source: kyledam/wan_lora) ---
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/Blink_Squatting_Cowgirl_Position_I2V_HIGH.safetensors" "$COMFY/models/loras/Blink_Squatting_Cowgirl_Position_I2V_HIGH.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/Blink_Squatting_Cowgirl_Position_I2V_LOW.safetensors" "$COMFY/models/loras/Blink_Squatting_Cowgirl_Position_I2V_LOW.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGOON_Blink_Blowjob_I2V_HIGH.safetensors" "$COMFY/models/loras/iGOON_Blink_Blowjob_I2V_HIGH(1).safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGOON_Blink_Blowjob_I2V_LOW.safetensors" "$COMFY/models/loras/iGOON_Blink_Blowjob_I2V_LOW(1).safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Back_Doggystyle_HIGH.safetensors" "$COMFY/models/loras/iGoon - Blink_Back_Doggystyle_HIGH.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Back_Doggystyle_LOW.safetensors" "$COMFY/models/loras/iGoon - Blink_Back_Doggystyle_LOW.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Facial_I2V_HIGH.safetensors" "$COMFY/models/loras/iGoon - Blink_Facial_I2V_HIGH.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Facial_I2V_LOW.safetensors" "$COMFY/models/loras/iGoon - Blink_Facial_I2V_LOW.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Front_Doggystyle_I2V_HIGH.safetensors" "$COMFY/models/loras/iGoon - Blink_Front_Doggystyle_HIGH.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Front_Doggystyle_I2V_LOW.safetensors" "$COMFY/models/loras/iGoon - Blink_Front_Doggystyle_LOW.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Handjob_I2V_HIGH.safetensors" "$COMFY/models/loras/iGoon - Blink_Handjob_I2V_HIGH.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Handjob_I2V_LOW.safetensors" "$COMFY/models/loras/iGoon - Blink_Handjob_I2V_LOW.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon_Blink_Missionary_I2V_HIGH%20v2.safetensors" "$COMFY/models/loras/iGoon_Blink_Missionary_I2V_HIGH v2.safetensors" 100000000
dl "https://huggingface.co/kyledam/wan_lora/resolve/main/iGoon%20-%20Blink_Missionary_I2V_LOW%20v2.safetensors" "$COMFY/models/loras/iGoon - Blink_Missionary_I2V_LOW v2.safetensors" 100000000
# --- Transition LoRA (source filename has no "v2.0"; workflow expects v2.0) ---
dl "https://huggingface.co/KeyOpening8063587/sid3l3g_transition/resolve/main/sid3l3g_transition_H.safetensors" "$COMFY/models/loras/sid3l3g_transition_v2.0_H.safetensors" 100000000
dl "https://huggingface.co/KeyOpening8063587/sid3l3g_transition/resolve/main/sid3l3g_transition_L.safetensors" "$COMFY/models/loras/sid3l3g_transition_v2.0_L.safetensors" 100000000
# (V2V undress LoRA removed in v4 — V2V lives in the separate wan22-v2v kit.)
# Encoded-name symlinks for the iGoon LoRAs (metadata stores some names URL-encoded).
cd "$COMFY/models/loras"
for pair in \
  "iGoon - Blink_Facial_I2V_HIGH.safetensors|iGoon%20-%20Blink_Facial_I2V_HIGH.safetensors" \
  "iGoon - Blink_Facial_I2V_LOW.safetensors|iGoon%20-%20Blink_Facial_I2V_LOW.safetensors" \
  "iGoon - Blink_Front_Doggystyle_HIGH.safetensors|iGoon%20-%20Blink_Front_Doggystyle_I2V_HIGH.safetensors" \
  "iGoon - Blink_Front_Doggystyle_LOW.safetensors|iGoon%20-%20Blink_Front_Doggystyle_I2V_LOW.safetensors" \
  "Blink_Squatting_Cowgirl_Position_I2V_LOW.safetensors|iGoon%20-%20Blink_Squatting_Cowgirl_Position_I2V_LOW.safetensors" \
  "iGoon - Blink_Handjob_I2V_HIGH.safetensors|iGoon%20-%20Blink_Handjob_I2V_HIGH.safetensors" \
  "iGoon - Blink_Handjob_I2V_LOW.safetensors|iGoon%20-%20Blink_Handjob_I2V_LOW.safetensors" \
  "iGOON_Blink_Blowjob_I2V_HIGH(1).safetensors|iGOON_Blink_Blowjob_I2V_HIGH%281%29.safetensors" \
  "iGOON_Blink_Blowjob_I2V_LOW(1).safetensors|iGOON_Blink_Blowjob_I2V_LOW%281%29.safetensors" \
  "iGoon_Blink_Missionary_I2V_HIGH v2.safetensors|iGoon_Blink_Missionary_I2V_HIGH%20v2.safetensors" \
  "iGoon - Blink_Missionary_I2V_LOW v2.safetensors|iGoon%20-%20Blink_Missionary_I2V_LOW%20v2.safetensors" \
  ; do real="${pair%%|*}"; enc="${pair##*|}"; [[ -f "$real" ]] && ln -sf "$real" "$enc"; done
cd - >/dev/null

# --- Workflows (I2V only), fetched from the same repo ---
dl "$REPO_RAW/Wan22-Akumaai-I2V.json" "$COMFY/user/default/workflows/Wan22-Akumaai-I2V.json" 1000
dl "$REPO_RAW/Wan22-Akumaai-I2V-API.json" "$WAN22_DIR/Wan22-Akumaai-I2V-API.json" 1000
# --- MP-sized I2V (new in v3): size in megapixels, aspect from the start image ---
dl "$REPO_RAW/Wan22-Akumaai-I2V-MP.json" "$COMFY/user/default/workflows/Wan22-Akumaai-I2V-MP.json" 1000
dl "$REPO_RAW/Wan22-Akumaai-I2V-MP-API.json" "$WAN22_DIR/Wan22-Akumaai-I2V-MP-API.json" 1000

# Install the seconds-input UI workflow alongside the existing MP workflow.
cat > "$COMFY/user/default/workflows/Wan22-Akumaai-I2V-MP-Seconds.json" <<'WAN22_MP_SECONDS_WORKFLOW'
{"last_node_id":203,"last_link_id":48,"nodes":[{"id":6,"type":"CLIPTextEncode","pos":[0,0],"size":[360,180],"flags":{},"order":3,"mode":0,"inputs":[{"name":"clip","type":"CLIP","link":1}],"outputs":[{"name":"CONDITIONING","type":"CONDITIONING","links":[18],"slot_index":0}],"properties":{"Node name for S&R":"CLIPTextEncode"},"widgets_values":["The woman opened her mouth wide and stuck out her tongue, revealing the inside of her mouth and her uvula.\nSemen is ejaculated from a penis directly onto the face of a woman who has her mouth wide open and her tongue sticking out.\nShe performs fellatio on the penis."]},{"id":7,"type":"CLIPTextEncode","pos":[380,0],"size":[360,180],"flags":{},"order":4,"mode":0,"inputs":[{"name":"clip","type":"CLIP","link":2}],"outputs":[{"name":"CONDITIONING","type":"CONDITIONING","links":[17],"slot_index":0}],"properties":{"Node name for S&R":"CLIPTextEncode"},"widgets_values":[""]},{"id":8,"type":"VAEDecode","pos":[760,0],"size":[360,180],"flags":{},"order":5,"mode":0,"inputs":[{"name":"samples","type":"LATENT","link":3},{"name":"vae","type":"VAE","link":4}],"outputs":[{"name":"IMAGE","type":"IMAGE","links":[15],"slot_index":0}],"properties":{"Node name for S&R":"VAEDecode"},"widgets_values":[]},{"id":39,"type":"VAELoader","pos":[1140,0],"size":[360,180],"flags":{},"order":6,"mode":0,"inputs":[],"outputs":[{"name":"VAE","type":"VAE","links":[4,20],"slot_index":0}],"properties":{"Node name for S&R":"VAELoader"},"widgets_values":["wan_2.1_vae.safetensors"]},{"id":54,"type":"ModelSamplingSD3","pos":[0,260],"size":[360,180],"flags":{},"order":7,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":5}],"outputs":[{"name":"MODEL","type":"MODEL","links":[8],"slot_index":0}],"properties":{"Node name for S&R":"ModelSamplingSD3"},"widgets_values":[2.0]},{"id":55,"type":"ModelSamplingSD3","pos":[380,260],"size":[360,180],"flags":{},"order":8,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":6}],"outputs":[{"name":"MODEL","type":"MODEL","links":[12],"slot_index":0}],"properties":{"Node name for S&R":"ModelSamplingSD3"},"widgets_values":[2.0]},{"id":57,"type":"KSamplerAdvanced","pos":[760,260],"size":[360,180],"flags":{},"order":9,"mode":0,"inputs":[{"name":"latent_image","type":"LATENT","link":7},{"name":"model","type":"MODEL","link":8},{"name":"negative","type":"CONDITIONING","link":9},{"name":"positive","type":"CONDITIONING","link":10}],"outputs":[{"name":"LATENT","type":"LATENT","links":[11],"slot_index":0}],"properties":{"Node name for S&R":"KSamplerAdvanced"},"widgets_values":["enable",321652652,"fixed",4,1.0,"euler","simple",0,1,"enable"]},{"id":58,"type":"KSamplerAdvanced","pos":[1140,260],"size":[360,180],"flags":{},"order":10,"mode":0,"inputs":[{"name":"latent_image","type":"LATENT","link":11},{"name":"model","type":"MODEL","link":12},{"name":"negative","type":"CONDITIONING","link":13},{"name":"positive","type":"CONDITIONING","link":14}],"outputs":[{"name":"LATENT","type":"LATENT","links":[3],"slot_index":0}],"properties":{"Node name for S&R":"KSamplerAdvanced"},"widgets_values":["disable",321652652,"fixed",4,1.0,"euler","simple",1,10000,"disable"]},{"id":77,"type":"UNETLoader","pos":[0,520],"size":[360,180],"flags":{},"order":11,"mode":0,"inputs":[],"outputs":[{"name":"MODEL","type":"MODEL","links":[23],"slot_index":0}],"properties":{"Node name for S&R":"UNETLoader"},"widgets_values":["wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H.safetensors","default"]},{"id":97,"type":"CLIPLoader","pos":[380,520],"size":[360,180],"flags":{},"order":12,"mode":0,"inputs":[],"outputs":[{"name":"CLIP","type":"CLIP","links":[1,2],"slot_index":0}],"properties":{"Node name for S&R":"CLIPLoader"},"widgets_values":["umt5_xxl_fp8_e4m3fn_scaled.safetensors","wan","default"]},{"id":99,"type":"VHS_VideoCombine","pos":[760,520],"size":[360,180],"flags":{},"order":13,"mode":0,"inputs":[{"name":"images","type":"IMAGE","link":15},{"name":"frame_rate","type":"FLOAT","widget":{"name":"frame_rate"},"link":48}],"outputs":[],"properties":{"Node name for S&R":"VHS_VideoCombine"},"widgets_values":{"frame_rate":24.0,"loop_count":0,"filename_prefix":"video/akumaai_i2v","format":"video/h264-mp4","pingpong":false,"save_output":true,"pix_fmt":"yuv420p","crf":14,"save_metadata":true,"trim_to_audio":false}},{"id":103,"type":"UNETLoader","pos":[1140,520],"size":[360,180],"flags":{},"order":14,"mode":0,"inputs":[],"outputs":[{"name":"MODEL","type":"MODEL","links":[31],"slot_index":0}],"properties":{"Node name for S&R":"UNETLoader"},"widgets_values":["wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8L.safetensors","default"]},{"id":106,"type":"LoadImage","pos":[0,780],"size":[360,180],"flags":{},"order":15,"mode":0,"inputs":[],"outputs":[{"name":"IMAGE","type":"IMAGE","links":[39],"slot_index":0},{"name":"MASK","type":"MASK","links":[],"slot_index":1}],"properties":{"Node name for S&R":"LoadImage"},"widgets_values":["input.png","image"]},{"id":107,"type":"WanImageToVideo","pos":[380,780],"size":[360,180],"flags":{},"order":16,"mode":0,"inputs":[{"name":"clip_vision_output","type":"CLIP_VISION_OUTPUT","link":16},{"name":"negative","type":"CONDITIONING","link":17},{"name":"positive","type":"CONDITIONING","link":18},{"name":"vae","type":"VAE","link":20},{"name":"start_image","type":"IMAGE","link":41},{"name":"width","type":"INT","link":42},{"name":"height","type":"INT","link":43},{"name":"length","type":"INT","widget":{"name":"length"},"link":46}],"outputs":[{"name":"CONDITIONING","type":"CONDITIONING","links":[10,14],"slot_index":0},{"name":"CONDITIONING","type":"CONDITIONING","links":[9,13],"slot_index":1},{"name":"LATENT","type":"LATENT","links":[7],"slot_index":2}],"properties":{"Node name for S&R":"WanImageToVideo"},"widgets_values":[864,480,161,1]},{"id":108,"type":"CLIPVisionLoader","pos":[760,780],"size":[360,180],"flags":{},"order":17,"mode":0,"inputs":[],"outputs":[{"name":"CLIP_VISION","type":"CLIP_VISION","links":[21],"slot_index":0}],"properties":{"Node name for S&R":"CLIPVisionLoader"},"widgets_values":["clip-vision_vit-h.safetensors"]},{"id":109,"type":"CLIPVisionEncode","pos":[1140,780],"size":[360,180],"flags":{},"order":18,"mode":0,"inputs":[{"name":"clip_vision","type":"CLIP_VISION","link":21},{"name":"image","type":"IMAGE","link":44}],"outputs":[{"name":"CLIP_VISION_OUTPUT","type":"CLIP_VISION_OUTPUT","links":[16],"slot_index":0}],"properties":{"Node name for S&R":"CLIPVisionEncode"},"widgets_values":["none"]},{"id":110,"type":"LoraLoaderModelOnly","pos":[0,1040],"size":[360,180],"flags":{},"order":19,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":23}],"outputs":[{"name":"MODEL","type":"MODEL","links":[24],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon - Blink_Back_Doggystyle_HIGH.safetensors",0.1]},{"id":111,"type":"LoraLoaderModelOnly","pos":[380,1040],"size":[360,180],"flags":{},"order":20,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":24}],"outputs":[{"name":"MODEL","type":"MODEL","links":[25],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Facial_I2V_HIGH.safetensors",0.1]},{"id":112,"type":"LoraLoaderModelOnly","pos":[760,1040],"size":[360,180],"flags":{},"order":21,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":25}],"outputs":[{"name":"MODEL","type":"MODEL","links":[26],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Front_Doggystyle_I2V_HIGH.safetensors",0.1]},{"id":113,"type":"LoraLoaderModelOnly","pos":[1140,1040],"size":[360,180],"flags":{},"order":22,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":26}],"outputs":[{"name":"MODEL","type":"MODEL","links":[27],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Handjob_I2V_HIGH.safetensors",0.1]},{"id":114,"type":"LoraLoaderModelOnly","pos":[0,1300],"size":[360,180],"flags":{},"order":23,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":27}],"outputs":[{"name":"MODEL","type":"MODEL","links":[28],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGOON_Blink_Blowjob_I2V_HIGH%281%29.safetensors",0.1]},{"id":115,"type":"LoraLoaderModelOnly","pos":[380,1300],"size":[360,180],"flags":{},"order":24,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":28}],"outputs":[{"name":"MODEL","type":"MODEL","links":[29],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon_Blink_Missionary_I2V_HIGH%20v2.safetensors",0.1]},{"id":116,"type":"LoraLoaderModelOnly","pos":[760,1300],"size":[360,180],"flags":{},"order":25,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":29}],"outputs":[{"name":"MODEL","type":"MODEL","links":[30],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["Blink_Squatting_Cowgirl_Position_I2V_HIGH.safetensors",0.1]},{"id":117,"type":"LoraLoaderModelOnly","pos":[1140,1300],"size":[360,180],"flags":{},"order":26,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":30}],"outputs":[{"name":"MODEL","type":"MODEL","links":[5],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["sid3l3g_transition_v2.0_H.safetensors",0.1]},{"id":118,"type":"LoraLoaderModelOnly","pos":[0,1560],"size":[360,180],"flags":{},"order":27,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":31}],"outputs":[{"name":"MODEL","type":"MODEL","links":[32],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon - Blink_Back_Doggystyle_LOW.safetensors",0.1]},{"id":119,"type":"LoraLoaderModelOnly","pos":[380,1560],"size":[360,180],"flags":{},"order":28,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":32}],"outputs":[{"name":"MODEL","type":"MODEL","links":[33],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Facial_I2V_LOW.safetensors",0.1]},{"id":120,"type":"LoraLoaderModelOnly","pos":[760,1560],"size":[360,180],"flags":{},"order":29,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":33}],"outputs":[{"name":"MODEL","type":"MODEL","links":[34],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Front_Doggystyle_I2V_LOW.safetensors",0.1]},{"id":121,"type":"LoraLoaderModelOnly","pos":[1140,1560],"size":[360,180],"flags":{},"order":30,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":34}],"outputs":[{"name":"MODEL","type":"MODEL","links":[35],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Handjob_I2V_LOW.safetensors",0.1]},{"id":122,"type":"LoraLoaderModelOnly","pos":[0,1820],"size":[360,180],"flags":{},"order":31,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":35}],"outputs":[{"name":"MODEL","type":"MODEL","links":[36],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGOON_Blink_Blowjob_I2V_LOW%281%29.safetensors",0.1]},{"id":123,"type":"LoraLoaderModelOnly","pos":[380,1820],"size":[360,180],"flags":{},"order":32,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":36}],"outputs":[{"name":"MODEL","type":"MODEL","links":[37],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Missionary_I2V_LOW%20v2.safetensors",0.1]},{"id":124,"type":"LoraLoaderModelOnly","pos":[760,1820],"size":[360,180],"flags":{},"order":33,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":37}],"outputs":[{"name":"MODEL","type":"MODEL","links":[38],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["iGoon%20-%20Blink_Squatting_Cowgirl_Position_I2V_LOW.safetensors",0.1]},{"id":125,"type":"LoraLoaderModelOnly","pos":[1140,1820],"size":[360,180],"flags":{},"order":34,"mode":0,"inputs":[{"name":"model","type":"MODEL","link":38}],"outputs":[{"name":"MODEL","type":"MODEL","links":[6],"slot_index":0}],"properties":{"Node name for S&R":"LoraLoaderModelOnly"},"widgets_values":["sid3l3g_transition_v2.0_L.safetensors",0.1]},{"id":130,"type":"ImageScaleToTotalPixels","pos":[0,2080],"size":[360,180],"flags":{},"order":103,"mode":0,"inputs":[{"name":"image","type":"IMAGE","link":39}],"outputs":[{"name":"IMAGE","type":"IMAGE","links":[40,41,44],"slot_index":0}],"properties":{"Node name for S&R":"ImageScaleToTotalPixels"},"widgets_values":["lanczos",0.4,16]},{"id":131,"type":"GetImageSize","pos":[380,2080],"size":[360,120],"flags":{},"order":104,"mode":0,"inputs":[{"name":"image","type":"IMAGE","link":40}],"outputs":[{"name":"width","type":"INT","links":[42],"slot_index":0},{"name":"height","type":"INT","links":[43],"slot_index":1},{"name":"batch_size","type":"INT","links":[],"slot_index":2}],"properties":{"Node name for S&R":"GetImageSize"},"widgets_values":[]},{"id":200,"type":"Note","pos":[760,2080],"size":[760,460],"flags":{},"order":105,"mode":0,"inputs":[],"outputs":[],"title":"サイズ早見表","properties":{"text":"サイズ早見表 (MP → 解像度 / 16px刻み)\n0.2MP:  16:9 608x336 | 9:16 336x592 | 1:1 464x464 | 4:3 528x400 | 3:4 400x528\n0.4MP:  16:9 864x480 | 9:16 480x848 | 1:1 640x640 | 4:3 752x560 | 3:4 560x752\n0.6MP:  16:9 1056x592 | 9:16 592x1056 | 1:1 800x800 | 4:3 912x688 | 3:4 688x912\n0.98MP: 16:9 1344x752 | 9:16 768x1360 | 1:1 1008x1008 | 4:3 1168x880 | 3:4 880x1168\n※元画像のアスペクトで変わるから目安だよ。\n※MPは下の Scale Image to Total Pixels の megapixels で変えるよ。\n\nfps・フレーム・秒数 (秒 = 長さ ÷ fps)\n10fps: 21f=2.1秒 41f=4.1秒 61f=6.1秒 81f=8.1秒 101f=10.1秒 121f=12.1秒 141f=14.1秒 161f=16.1秒\n16fps: 21f=1.3秒 41f=2.6秒 61f=3.8秒 81f=5.1秒 101f=6.3秒 121f=7.6秒 141f=8.8秒 161f=10.1秒\n20fps: 21f=1.1秒 41f=2.1秒 61f=3.1秒 81f=4.1秒 101f=5.1秒 121f=6.1秒 141f=7.1秒 161f=8.1秒\n24fps: 21f=0.9秒 41f=1.7秒 61f=2.5秒 81f=3.4秒 101f=4.2秒 121f=5.0秒 141f=5.9秒 161f=6.7秒\n※よく使う組み合わせ: 元動画と同じ 53f/10fps=5.3秒 | 5秒 81f/16fps=5.1秒 | 6.7秒 161f/24fps=6.7秒"},"widgets_values":["サイズ早見表 (MP → 解像度 / 16px刻み)\n0.2MP:  16:9 608x336 | 9:16 336x592 | 1:1 464x464 | 4:3 528x400 | 3:4 400x528\n0.4MP:  16:9 864x480 | 9:16 480x848 | 1:1 640x640 | 4:3 752x560 | 3:4 560x752\n0.6MP:  16:9 1056x592 | 9:16 592x1056 | 1:1 800x800 | 4:3 912x688 | 3:4 688x912\n0.98MP: 16:9 1344x752 | 9:16 768x1360 | 1:1 1008x1008 | 4:3 1168x880 | 3:4 880x1168\n※元画像のアスペクトで変わるから目安だよ。\n※MPは下の Scale Image to Total Pixels の megapixels で変えるよ。\n\nfps・フレーム・秒数 (秒 = 長さ ÷ fps)\n10fps: 21f=2.1秒 41f=4.1秒 61f=6.1秒 81f=8.1秒 101f=10.1秒 121f=12.1秒 141f=14.1秒 161f=16.1秒\n16fps: 21f=1.3秒 41f=2.6秒 61f=3.8秒 81f=5.1秒 101f=6.3秒 121f=7.6秒 141f=8.8秒 161f=10.1秒\n20fps: 21f=1.1秒 41f=2.1秒 61f=3.1秒 81f=4.1秒 101f=5.1秒 121f=6.1秒 141f=7.1秒 161f=8.1秒\n24fps: 21f=0.9秒 41f=1.7秒 61f=2.5秒 81f=3.4秒 101f=4.2秒 121f=5.0秒 141f=5.9秒 161f=6.7秒\n※よく使う組み合わせ: 元動画と同じ 53f/10fps=5.3秒 | 5秒 81f/16fps=5.1秒 | 6.7秒 161f/24fps=6.7秒"],"color":"#432","bgcolor":"#653"},{"id":201,"type":"PrimitiveFloat","pos":[-680,780],"size":[270,90],"flags":{},"order":0,"mode":0,"inputs":[],"outputs":[{"localized_name":"浮動小数点","name":"FLOAT","type":"FLOAT","links":[45]}],"title":"動画の長さ（秒） / Duration (seconds)","properties":{"cnr_id":"comfy-core","ver":"0.33.0","Node name for S&R":"PrimitiveFloat"},"widgets_values":[6.7],"widgets_values_named":{"value":6.7}},{"id":202,"type":"ComfyMathExpression","pos":[-380,780],"size":[360,170],"flags":{"collapsed":false},"order":2,"mode":0,"inputs":[{"label":"a","localized_name":"a","name":"values.a","type":"FLOAT,INT,BOOLEAN","link":45},{"localized_name":"b","name":"values.b","shape":7,"type":"FLOAT,INT,BOOLEAN","link":47,"label":"b"}],"outputs":[{"localized_name":"浮動小数点","name":"FLOAT","type":"FLOAT","links":null},{"localized_name":"整数","name":"INT","type":"INT","links":[46]},{"localized_name":"BOOL","name":"BOOL","type":"BOOLEAN","links":null}],"properties":{"cnr_id":"comfy-core","ver":"0.33.0","Node name for S&R":"ComfyMathExpression"},"widgets_values":["4 * min(4095, max(1, round(a * b / 4))) + 1"],"widgets_values_named":{"expression":"4 * min(4095, max(1, round(a * b / 4))) + 1"},"title":"秒 → フレーム"},{"id":203,"type":"PrimitiveFloat","pos":[-680,925],"size":[270,90],"flags":{},"order":1,"mode":0,"inputs":[],"outputs":[{"localized_name":"浮動小数点","name":"FLOAT","type":"FLOAT","links":[47,48]}],"title":"フレームレート（fps）","properties":{"cnr_id":"comfy-core","ver":"0.33.0","Node name for S&R":"PrimitiveFloat"},"widgets_values":[24],"widgets_values_named":{"value":24}}],"links":[[1,97,0,6,0,"CLIP"],[2,97,0,7,0,"CLIP"],[3,58,0,8,0,"LATENT"],[4,39,0,8,1,"VAE"],[5,117,0,54,0,"MODEL"],[6,125,0,55,0,"MODEL"],[7,107,2,57,0,"LATENT"],[8,54,0,57,1,"MODEL"],[9,107,1,57,2,"CONDITIONING"],[10,107,0,57,3,"CONDITIONING"],[11,57,0,58,0,"LATENT"],[12,55,0,58,1,"MODEL"],[13,107,1,58,2,"CONDITIONING"],[14,107,0,58,3,"CONDITIONING"],[15,8,0,99,0,"IMAGE"],[16,109,0,107,0,"CLIP_VISION_OUTPUT"],[17,7,0,107,1,"CONDITIONING"],[18,6,0,107,2,"CONDITIONING"],[20,39,0,107,3,"VAE"],[21,108,0,109,0,"CLIP_VISION"],[23,77,0,110,0,"MODEL"],[24,110,0,111,0,"MODEL"],[25,111,0,112,0,"MODEL"],[26,112,0,113,0,"MODEL"],[27,113,0,114,0,"MODEL"],[28,114,0,115,0,"MODEL"],[29,115,0,116,0,"MODEL"],[30,116,0,117,0,"MODEL"],[31,103,0,118,0,"MODEL"],[32,118,0,119,0,"MODEL"],[33,119,0,120,0,"MODEL"],[34,120,0,121,0,"MODEL"],[35,121,0,122,0,"MODEL"],[36,122,0,123,0,"MODEL"],[37,123,0,124,0,"MODEL"],[38,124,0,125,0,"MODEL"],[39,106,0,130,0,"IMAGE"],[40,130,0,131,0,"IMAGE"],[41,130,0,107,4,"IMAGE"],[42,131,0,107,5,"INT"],[43,131,1,107,6,"INT"],[44,130,0,109,1,"IMAGE"],[45,201,0,202,0,"FLOAT"],[46,202,1,107,7,"INT"],[47,203,0,202,1,"FLOAT"],[48,203,0,99,1,"FLOAT"]],"groups":[],"config":{},"extra":{"ds":{"scale":0.6,"offset":[20,20]}},"version":0.4}
WAN22_MP_SECONDS_WORKFLOW
# (V2V undress workflows removed in v4 — V2V lives in the separate wan22-v2v kit.)
"$PYTHON" - <<'MAKE_EXAMPLE'
from pathlib import Path
import os
root=Path(os.environ['WAN22_DIR']); p=root/'ComfyUI/input/input.png'
if not p.exists():
    from PIL import Image,ImageDraw
    im=Image.new('RGB',(720,400),(200,200,200)); d=ImageDraw.Draw(im)
    d.text((20,180),'Replace input.png with your start image',fill=(0,0,0))
    im.save(p)
print('Placeholder start image:',p)
MAKE_EXAMPLE
cat > "$WAN22_DIR/README.md" <<'WAN22_README'
# Wan 2.2 Akumaai I2V kit (v4, I2V-only)

## I2V
Source: the 4 videos shared 2026-11-27, ComfyUI metadata read with ffprobe.
720x400, 53 frames, 10fps, steps 4, CFG 1.0, euler/simple, shift 2.0, seed 321652652.
Workflow: Wan22-Akumaai-I2V.json. Start image: ComfyUI/input/input.png.

## I2V-MP (new in v3, tested on Pod 2026-11-28)
Same I2V, but size is set in megapixels like 10Eros: ImageScaleToTotalPixels
(megapixels, default 0.4, 16px steps) scales the start image, aspect preserved.
Defaults: 161 frames, 24fps = 6.7s. A fresh 161-frame run takes ~5-6 min
(samplers ~3.5 min + VAE decode). For the original AKUMA speed/feel use
53 frames at 10fps (5.3s). MP size table is in a Note node in the workflow.
Workflow: Wan22-Akumaai-I2V-MP.json.

## Restart after a Pod reboot
On the RunPod Slim template, the launcher keeps the 8188 auth proxy
and starts Wan ComfyUI on 127.0.0.1:18188. After a Pod reboot run:
    bash /opt/wan22-akumaai/start-comfyui.sh

## How to run
1. Start ComfyUI: bash /opt/wan22-akumaai/start-comfyui.sh
2. In ComfyUI Workflows, open Wan22-Akumaai-I2V.json, Wan22-Akumaai-I2V-MP.json, or Wan22-Akumaai-I2V-MP-Seconds.json, then select Queue Prompt.
3. Output videos: ComfyUI/output/video/.

Total download ~38 GB. Container disk is deleted when the Pod is terminated.
(V2V undress lives in the separate wan22-v2v kit, not in this script.)
WAN22_README
cat > "$WAN22_DIR/start-comfyui.sh" <<'START'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORT="${WAN22_PORT:-8188}"
"$HERE/venv/bin/python" "$HERE/manage.py" --root "$HERE" --port "$PORT"
START
chmod +x "$WAN22_DIR/start-comfyui.sh"
cat > "$WAN22_DIR/restart-wan22-8188.sh" <<'RESTART'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WAN22_RESTART=1 exec bash "$HERE/start-comfyui.sh"
RESTART
chmod +x "$WAN22_DIR/restart-wan22-8188.sh"
cat > "$WAN22_DIR/manage.py" <<'MANAGE'
"""Start Wan ComfyUI, preserving the RunPod Slim authentication proxy."""
import argparse
import json
import os
import signal
import socket
import subprocess
import time
import urllib.error
import urllib.request
from pathlib import Path

TEMPLATE_COMFY = Path('/workspace/runpod-slim/ComfyUI')
PROXY = '/opt/comfyui-auth-proxy/auth_proxy.py'
PROXY_SETTINGS = {
    'COMFYUI_PUBLIC_PORT=8188',
    'COMFYUI_INTERNAL_PORT=18188',
    f'AUTH_PROXY="{PROXY}"',
}


def port_open(port):
    with socket.socket() as sock:
        sock.settimeout(1)
        return sock.connect_ex(('127.0.0.1', port)) == 0


def process_snapshot():
    for path in Path('/proc').iterdir():
        if not path.name.isdecimal():
            continue
        try:
            args = path.joinpath('cmdline').read_bytes().decode(errors='replace').rstrip('\0').split('\0')
            cwd = path.joinpath('cwd').resolve(strict=True)
        except OSError:
            continue
        yield int(path.name), cwd, args


def comfy_process(processes, directory, port):
    matches = [
        pid for pid, cwd, args in processes
        if cwd == directory and any(Path(arg).name == 'main.py' for arg in args[1:])
        and any(args[i:i+2] == ['--port', str(port)] for i in range(len(args)))
    ]
    return matches[0] if len(matches) == 1 else None


def get_json(port, route):
    with urllib.request.urlopen(f'http://127.0.0.1:{port}/{route}', timeout=3) as response:
        return json.load(response)


def verify_nodes(root, port):
    info = get_json(port, 'object_info')
    graph = json.loads((root/'Wan22-Akumaai-I2V-API.json').read_text())
    missing = ({node['class_type'] for node in graph.values()}
               | {'ComfyMathExpression', 'PrimitiveFloat'}) - set(info)
    if missing:
        raise SystemExit('Missing ComfyUI nodes: ' + ', '.join(sorted(missing)))


def stop_idle_comfy(pid, directory, port):
    queue = get_json(port, 'queue')
    if queue['queue_running'] or queue['queue_pending']:
        raise SystemExit('ComfyUI has queued work. Wait until the queue is empty and rerun start-comfyui.sh.')
    if comfy_process(process_snapshot(), directory, port) != pid:
        raise SystemExit('ComfyUI changed during startup. Rerun start-comfyui.sh.')
    os.kill(pid, signal.SIGTERM)
    for _ in range(30):
        if not port_open(port):
            return
        time.sleep(1)
    raise SystemExit(f'Port {port} stayed busy after stopping ComfyUI.')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--port', type=int, default=8188)
    args = parser.parse_args()
    root = args.root.resolve()
    comfy = root/'ComfyUI'
    port = args.port
    listen = '0.0.0.0'
    processes = list(process_snapshot())
    start_script = Path('/start.sh')
    template = port == 8188 and start_script.is_file() and PROXY_SETTINGS.issubset(
        start_script.read_text(errors='replace').splitlines()
    )
    if template:
        if not any(PROXY in cmdline for _, _, cmdline in processes) or not port_open(8188):
            raise SystemExit('RunPod auth proxy is unavailable on 8188. Restore the template proxy before starting Wan.')
        port, listen = 18188, '127.0.0.1'

    if port_open(port):
        existing = comfy_process(processes, comfy, port)
        if existing is not None:
            if os.environ.get('WAN22_RESTART') != '1':
                verify_nodes(root, port)
                print(f'READY: Wan ComfyUI is already running. Open service port {args.port}.')
                return
            stop_idle_comfy(existing, comfy, port)
        else:
            active = comfy_process(processes, TEMPLATE_COMFY, port) if template else None
            if active is None:
                raise SystemExit(f'Port {port} is occupied by an unrecognized process.')
            stop_idle_comfy(active, TEMPLATE_COMFY, port)

    env = os.environ.copy()
    env.update(HF_HOME=str(root/'cache/hf'), PYTHONUNBUFFERED='1')
    log = root/'comfyui.log'
    with log.open('ab', buffering=0) as stream:
        proc = subprocess.Popen(
            [str(root/'venv/bin/python'), str(comfy/'main.py'), '--listen', listen,
             '--port', str(port), '--disable-auto-launch'],
            cwd=comfy, env=env, stdout=stream, stderr=subprocess.STDOUT,
            start_new_session=True,
        )
    (root/'comfyui.pid').write_text(str(proc.pid))
    for _ in range(180):
        if proc.poll() is not None:
            raise SystemExit(f'ComfyUI exited. See {log}')
        try:
            verify_nodes(root, port)
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            time.sleep(1)
            continue
        if comfy_process(process_snapshot(), comfy, port) != proc.pid:
            raise SystemExit(f'Could not verify the Wan ComfyUI process on port {port}. See {log}')
        print(f'READY: Wan ComfyUI at {listen}:{port}. Open service port {args.port}.', flush=True)
        return
    proc.terminate()
    raise SystemExit(f'ComfyUI did not become ready within 180 checks. See {log}')


if __name__ == '__main__':
    main()
MANAGE
if [[ "$WAN22_NO_START" != 1 ]]; then
  "$WAN22_DIR/start-comfyui.sh"
else
  echo "Install complete. To start ComfyUI: bash $WAN22_DIR/start-comfyui.sh"
fi
printf '\nOpen the Pod HTTP service on port %s. Workflows: Wan22-Akumaai-I2V.json, Wan22-Akumaai-I2V-MP.json, and Wan22-Akumaai-I2V-MP-Seconds.json.\n' "$WAN22_PORT"
echo 'Total download ~38 GB (base 2x 13.3 GiB + text encoder ~6.7 GB + LoRAs ~3.9 GB + VAE/CLIP-Vision ~1.4 GB).'
echo 'I2V start image: replace '"$WAN22_DIR/ComfyUI/input/input.png"' with your own image first.'
echo 'Output videos: '"$WAN22_DIR/ComfyUI/output"
echo 'ComfyUI log: '"$WAN22_DIR/comfyui.log"
echo 'Container disk is deleted when the Pod is terminated. Jupyter/FileBrowser were not restarted.'
