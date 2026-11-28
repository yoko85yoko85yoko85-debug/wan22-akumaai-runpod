# Wan 2.2 Akumaai I2V + V2V undress kit (v2)

Rebuilds the exact setup found in the 4 videos shared 2026-11-27
(ComfyUI metadata read from the MP4 files with ffprobe), plus a V2V
undress workflow that reuses the same base models.

## Install (one line, in a Pod Jupyter Terminal)

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/wan22-akumaai-runpod/main/install.sh -o /tmp/install-wan22-akumaai.sh && bash /tmp/install-wan22-akumaai.sh
```

Optional: `WAN22_DIR=/opt/wan22-akumaai WAN22_PORT=8188 WAN22_NO_START=1 CIVITAI_TOKEN=xxx bash /tmp/install-wan22-akumaai.sh`

Requires: Linux x86_64, root, Python 3.11-3.13, NVIDIA 24GB+ GPU,
CUDA 13-compatible driver, at least 70 GiB free (150 GB disk recommended).
Port 8188 is shared with the 10Eros install; the two cannot run at the same time
on the same port — use `WAN22_PORT=8189` if 10Eros is running.

## What it downloads (~39 GB)

- Base: Civitai 2053259, NSFW FAST MOVE V2 FP8 H (version 2477539) / L (2477548),
  renamed to `wan22EnhancedNSFWSVICamera_nsfwFASTMOVEV2FP8H.safetensors` / `...FP8L.safetensors`
- Text encoder: `umt5_xxl_fp8_e4m3fn_scaled.safetensors` (Comfy-Org/Wan-2.2)
- VAE: `wan_2.1_vae.safetensors`
- CLIP Vision: `clip-vision_vit-h.safetensors`
- LoRAs: iGoon Blink 7 types x High/Low at 0.1, `sid3l3g_transition_v2.0_H/L` at 0.1,
  `lightx2v_I2V_14B_480p_cfg_step_distill_rank128_bf16.safetensors`,
  plus V2V undress LoRA `change_clothes_to_nothing_000012800.safetensors`
  (fahimwork/wan2.2Lora, ~344 MB)
- ComfyUI (pinned rev) + VideoHelperSuite, workflows below

## Workflows in this repo

- `Wan22-Akumaai-I2V.json` + `Wan22-Akumaai-I2V-API.json` — I2V, 720x400,
  53 frames, 10fps, steps 4, CFG 1.0, euler/simple, shift 2.0, seed 321652652.
  Start image: `ComfyUI/input/input.png`.
- `Wan22-V2V-Undress.json` + `Wan22-V2V-Undress-API.json` — V2V undress.
  Source video: `ComfyUI/input/input.mp4` (105 frames max, 720x480, 20fps).
  VAEEncode -> KSamplerAdvanced High/Low, 8 steps, High start_at_step=2
  (~0.75 denoise). Undress LoRA at 1.0 on both chains. Audio is passed
  through from the source video, not generated. Output:
  `video/wan22_v2v_undress`, crf 16, 20fps.

## How to run

1. Start ComfyUI: `bash /opt/wan22-akumaai/start-comfyui.sh`
2. In ComfyUI Workflows, open `Wan22-Akumaai-I2V.json` or `Wan22-V2V-Undress.json`, Queue Prompt.
3. Output videos: `ComfyUI/output/video/`.

## Notes

- Same config does NOT guarantee a pixel-identical video: seed + start image + same files get you close, GPU/ComfyUI version drift changes 4-step sampling.
- Civitai base download works without a token as of 2026-11-27. If it ever 403s, set `CIVITAI_TOKEN` and re-run, or download versions 2477539/2477548 manually from Civitai model 2053259.
- V2V is untested on GPU. Tuning: clothes stay -> lower High start_at_step (2->1->0); face/motion drifts -> raise it (2->3) or lower LoRA to 0.7.
- Container disk is deleted when the Pod is terminated.
