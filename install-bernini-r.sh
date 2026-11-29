#!/usr/bin/env bash
# Bernini-R add-on for the Wan 2.2 Akumaai kit — DRAFT, untested on GPU.
# Built 2026-11-28 after verifying the official ComfyUI docs + Comfy-Org/Bernini-R.
#
# CORRECTION to the earlier chat answer (2026-11-28 19:48 JST):
# - The 14B model is NOT a single "neuregex/Bernini-R-fp8 ~40GB" file.
#   Official files live in Comfy-Org/Bernini-R as a High/Low expert pair:
#     wan2.2_bernini_r_high_noise_fp8_scaled.safetensors
#     wan2.2_bernini_r_low_noise_fp8_scaled.safetensors
#   (fp8 versions ~15.6GB each, ~31GB total; fp16 pair also exists,
#   ~27GB per expert.)
# - The 1.3B model is a SINGLE file: wan2.1_bernini_1.3B_fp16.safetensors
#   (~2.6GB, Wan2.1-based). ByteDance notes it performs close to 14B on
#   simple tasks such as style transfer, watermark/subtitle removal and
#   local editing, while lagging on complex human generation.
# - No neuregex node pack is required: recent ComfyUI ships native
#   Bernini-R workflow templates (Workflow -> Browse Templates -> Video).
#   A community wrapper (ComfyUI-BerniniR, listed on comfy.icu) exists as
#   a fallback only if the templates are missing from the Pod's ComfyUI.
#
# What this script downloads (into the existing Wan22 kit dir):
#   BERNINI_SIZE=1.3b (default): the single 1.3B fp16 file only.
#   BERNINI_SIZE=14b: the fp8_scaled High+Low pair + the 4-step LoRA
#     lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors.
# Reused from the kit, no re-download: umt5_xxl_fp8_e4m3fn_scaled (text
# encoder) and wan_2.1_vae.safetensors (VAE). If ComfyUI asks for the VAE
# under the docs name Wan2_1_VAE_bf16.safetensors, this script symlinks it.
#
# RESOLVED 2026-11-29 — 4-step LoRA: the docs filename exists on HF.
# The official docs link (Kijai/WanVideo_comfy) 404s, but the exact file
# lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors
# (631 MB) is in banhkeomath2/wan21 (verified 2026-11-29, page crawled
# 2026-11-24) — a mirror, not the lightx2v org. The canonical lightx2v
# repo (lightx2v/Wan2.1-T2V-14B-StepDistill-CfgDistill-Lightx2v/loras)
# holds the same 631 MB weights under the newer name
# Wan21_T2V_14B_lightx2v_cfg_step_distill_lora_rank64.safetensors
# (verified 2026-11-29 06:36 JST). This script downloads the exact
# docs filename from the mirror so the template finds it by name.
# The 1.3B file's LoRA pairing is still unverified — try the template
# with no LoRA first if it loads.
#
# Bernini-R is a renderer-only Wan 2.2 editor (light/background/subject
# edits, v2v/rv2v). NOTE (corrected 2026-11-28): a verified 5ch post
# (thread 1786632759, post 777, 2026-08-19) reports comfy-host's
# Bernini-R "動画を編集" turned a normal selfie video into a nude one,
# so undress via Bernini-R is reported — but the same thread also
# reports deformed bodies/genitals ("謎の肉の塊") and quickly-blocked
# nude tricks, so quality/blocking is unstable. The Wan V2V masked
# workflow stays the primary undress route; Bernini-R is the
# light/background editor first.
#
# Usage (Pod Jupyter Terminal, as root, after the Wan22 kit is installed):
#   BERNINI_SIZE=1.3b bash install-bernini-r.sh
#   BERNINI_SIZE=14b  bash install-bernini-r.sh
set -euo pipefail
WAN22_DIR="${WAN22_DIR:-/opt/wan22-akumaai}"
BERNINI_SIZE="${BERNINI_SIZE:-1.3b}"
COMFY="$WAN22_DIR/ComfyUI"
[[ -d "$COMFY/models/diffusion_models" ]] || { echo "Wan22 kit not found at $COMFY — install the Wan22 kit first."; exit 1; }
[[ -f "$COMFY/models/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" ]] || echo "WARNING: text encoder umt5_xxl_fp8_e4m3fn_scaled.safetensors not found; Bernini-R needs it."
[[ -f "$COMFY/models/vae/wan_2.1_vae.safetensors" ]] || echo "WARNING: VAE wan_2.1_vae.safetensors not found; Bernini-R needs it."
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
HF_BERNINI="https://huggingface.co/Comfy-Org/Bernini-R/resolve/main"
case "$BERNINI_SIZE" in
  1.3b)
    dl "$HF_BERNINI/wan2.1_bernini_1.3B_fp16.safetensors" \
      "$COMFY/models/diffusion_models/wan2.1_bernini_1.3B_fp16.safetensors" 2000000000
    ;;
  14b)
    dl "$HF_BERNINI/wan2.2_bernini_r_high_noise_fp8_scaled.safetensors" \
      "$COMFY/models/diffusion_models/wan2.2_bernini_r_high_noise_fp8_scaled.safetensors" 10000000000
    dl "$HF_BERNINI/wan2.2_bernini_r_low_noise_fp8_scaled.safetensors" \
      "$COMFY/models/diffusion_models/wan2.2_bernini_r_low_noise_fp8_scaled.safetensors" 10000000000
    # 4-step LoRA (docs filename; mirror banhkeomath2/wan21 — the
    # Kijai/WanVideo_comfy link in the docs 404s; canonical lightx2v
    # repo has the same 631 MB weights under a different name).
    dl "https://huggingface.co/banhkeomath2/wan21/resolve/main/lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors" \
      "$COMFY/models/loras/lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors" 500000000
    ;;
  *) echo "BERNINI_SIZE must be 1.3b or 14b."; exit 1;;
esac
# VAE name alias used by the official docs page.
if [[ ! -f "$COMFY/models/vae/Wan2_1_VAE_bf16.safetensors" ]] && [[ -f "$COMFY/models/vae/wan_2.1_vae.safetensors" ]]; then
  ln -sf wan_2.1_vae.safetensors "$COMFY/models/vae/Wan2_1_VAE_bf16.safetensors"
  echo "VAE alias: Wan2_1_VAE_bf16.safetensors -> wan_2.1_vae.safetensors (same weights assumed; remove the link if ComfyUI reports a mismatch)."
fi
echo "Done. Restart ComfyUI, then Workflow -> Browse Templates -> Video -> Bernini-R (Video Edit / Image Edit)."
if [[ "$BERNINI_SIZE" == "14b" ]]; then echo "14B: High/Low fp8 pair + 4-step LoRA downloaded (4 steps, CFG 1.0)."; else echo "1.3B: no LoRA downloaded — try the template with no LoRA first; more steps (25-50) without acceleration."; fi
