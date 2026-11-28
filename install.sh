#!/usr/bin/env bash
# Wan 2.2 Akumaai I2V + V2V undress kit, v3.
# v3 adds: MP-sized I2V workflow (161f/24fps default), restart script for the
# RunPod 8188 auth-proxy conflict, and the iGoon Front Doggystyle LOW fix
# (HF URL now has _I2V_; Front symlinks point at the downloaded filenames).
# I2V: rebuilds the setup found in the 4 videos shared 2026-11-27
# (base wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H/L, 720x400, 53 frames,
# 10fps, steps 4, CFG 1.0, euler/simple, shift 2.0, seed 321652652).
# V2V: upload a source video, remove the clothes, keep motion and audio.
# Total download ~39 GB. Needs 24GB GPU, 150GB disk recommended.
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
# VideoHelperSuite provides VHS_VideoCombine and VHS_LoadVideo. Required for I2V and V2V.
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
# --- V2V undress LoRA (new in v2) ---
dl "https://huggingface.co/fahimwork/wan2.2Lora/resolve/main/change_clothes_to_nothing_000012800.safetensors" "$COMFY/models/loras/change_clothes_to_nothing_000012800.safetensors" 200000000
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

# --- Workflows (I2V + V2V), fetched from the same repo ---
dl "$REPO_RAW/Wan22-Akumaai-I2V.json" "$COMFY/user/default/workflows/Wan22-Akumaai-I2V.json" 1000
dl "$REPO_RAW/Wan22-Akumaai-I2V-API.json" "$WAN22_DIR/Wan22-Akumaai-I2V-API.json" 1000
# --- MP-sized I2V (new in v3): size in megapixels, aspect from the start image ---
dl "$REPO_RAW/Wan22-Akumaai-I2V-MP.json" "$COMFY/user/default/workflows/Wan22-Akumaai-I2V-MP.json" 1000
dl "$REPO_RAW/Wan22-Akumaai-I2V-MP-API.json" "$WAN22_DIR/Wan22-Akumaai-I2V-MP-API.json" 1000
# --- Restart script (new in v3): Pod restart brings back the template proxy on 8188 ---
dl "$REPO_RAW/restart-wan22-8188.sh" "$WAN22_DIR/restart-wan22-8188.sh" 100
chmod +x "$WAN22_DIR/restart-wan22-8188.sh"
dl "$REPO_RAW/Wan22-V2V-Undress.json" "$COMFY/user/default/workflows/Wan22-V2V-Undress.json" 1000
dl "$REPO_RAW/Wan22-V2V-Undress-API.json" "$WAN22_DIR/Wan22-V2V-Undress-API.json" 1000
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
print('V2V: put your source video as ComfyUI/input/input.mp4 (105 frames max, 720x480, 20fps is the tested shape).')
MAKE_EXAMPLE
cat > "$WAN22_DIR/README.md" <<'WAN22_README'
# Wan 2.2 Akumaai I2V + V2V undress kit (v2)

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
The RunPod template owns port 8188 with an auth proxy + restart loop.
After a reboot run: bash /opt/wan22-akumaai/restart-wan22-8188.sh

## V2V undress
Upload a source video, remove the clothes, keep motion and audio.
Workflow: Wan22-V2V-Undress.json. Source video: ComfyUI/input/input.mp4
(105 frames max, 720x480, 20fps). VAEEncode -> KSamplerAdvanced High/Low,
8 steps, High start_at_step=2 (~0.75 denoise). Undress LoRA
change_clothes_to_nothing_000012800.safetensors at 1.0 on both chains.
Audio is passed through from the source video, not generated.
Output: video/wan22_v2v_undress, crf 16, 20fps.
Tuning: clothes stay -> lower High start_at_step (2->1->0); face/motion
drifts -> raise it (2->3) or lower LoRA to 0.7. Out of memory -> lower
resolution or frame_load_cap to 53/81.

## How to run
1. Start ComfyUI: bash /opt/wan22-akumaai/start-comfyui.sh
2. In ComfyUI Workflows, open Wan22-Akumaai-I2V.json or Wan22-V2V-Undress.json, Queue Prompt.
3. Output videos: ComfyUI/output/video/.

Total download ~39 GB. Container disk is deleted when the Pod is terminated.
WAN22_README
cat > "$WAN22_DIR/start-comfyui.sh" <<'START'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORT="${WAN22_PORT:-8188}"
"$HERE/venv/bin/python" "$HERE/manage.py" --root "$HERE" --port "$PORT"
START
chmod +x "$WAN22_DIR/start-comfyui.sh"
cat > "$WAN22_DIR/manage.py" <<'MANAGE'
"""Start ComfyUI on the requested port and wait until /object_info answers."""
import argparse,json,subprocess,sys,time,urllib.request,urllib.error
from pathlib import Path
def main():
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--port',type=int,default=8188);a=p.parse_args()
    import os
    env2=os.environ.copy();env2.update({"HF_HOME":str(a.root/'cache/hf'),"PYTHONUNBUFFERED":"1"})
    log=a.root/'comfyui.log'
    with log.open('ab',buffering=0) as f:
        proc=subprocess.Popen([str(a.root/'venv/bin/python'),str(a.root/'ComfyUI/main.py'),'--listen','0.0.0.0','--port',str(a.port),'--disable-auto-launch', '--enable-cors-header'],cwd=a.root/'ComfyUI',env=env2,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
    (a.root/'comfyui.pid').write_text(str(proc.pid))
    for _ in range(180):
        if proc.poll() is not None: raise SystemExit(f'ComfyUI exited. See {log}')
        try:
            with urllib.request.urlopen(f'http://127.0.0.1:{a.port}/object_info',timeout=3) as r: info=json.load(r)
            graph=json.loads((a.root/'Wan22-Akumaai-I2V-API.json').read_text())
            missing={n['class_type'] for n in graph.values()}-set(info)
            if missing: raise SystemExit('Missing core nodes: '+', '.join(sorted(missing)))
            print(f'READY: ComfyUI on port {a.port}; Wan22 core nodes verified. GPU generation remains untested on this Pod.',flush=True)
            return
        except (urllib.error.URLError,TimeoutError,ConnectionError): time.sleep(1)
    raise SystemExit(f'ComfyUI did not become ready within 180s; see {log}')
if __name__=='__main__': main()
MANAGE
if [[ "$WAN22_NO_START" != 1 ]]; then
  "$WAN22_DIR/start-comfyui.sh"
else
  echo "Install complete. To start ComfyUI: bash $WAN22_DIR/start-comfyui.sh"
fi
printf '\nOpen the Pod HTTP service on port %s. Workflows: Wan22-Akumaai-I2V.json, Wan22-Akumaai-I2V-MP.json and Wan22-V2V-Undress.json.\n' "$WAN22_PORT"
echo 'Total download ~39 GB (base 2x 13.3 GiB + text encoder ~6.7 GB + LoRAs ~4.2 GB + VAE/CLIP-Vision ~1.4 GB).'
echo 'I2V start image: replace '"$WAN22_DIR/ComfyUI/input/input.png"' with your own image first.'
echo 'V2V source video: put your video at '"$WAN22_DIR/ComfyUI/input/input.mp4"' (105 frames max, 720x480, 20fps).'
echo 'Output videos: '"$WAN22_DIR/ComfyUI/output"
echo 'ComfyUI log: '"$WAN22_DIR/comfyui.log"
echo 'Container disk is deleted when the Pod is terminated. Jupyter/FileBrowser were not restarted.'
