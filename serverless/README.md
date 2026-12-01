# Wan 2.2 MP on RunPod Serverless

In RunPod Serverless, choose **Deploy from GitHub**, select this repository and
the `main` branch, and use the root `Dockerfile`. Choose a CUDA 13-compatible
GPU and driver. A 24 GB GPU is the installer baseline. Longer clips might need
more VRAM. Set active workers to 0 to scale to zero. Allocate at least 70 GB of
container disk and allow enough execution time for cold downloads and inference.

The image contains ComfyUI and VideoHelperSuite. The first generation on an
empty worker downloads the models and LoRAs into `/models`. Warm jobs reuse
these files. A new worker can need to download them again. No Network Volume
is needed. If Civitai requires authentication for the two checkpoint files,
provide `CIVITAI_TOKEN` as a RunPod endpoint secret.

Send `{"input":{"diagnose":true}}` to confirm that the worker responds.
This request does not start inference or download models.

For generation, submit a job to the endpoint's `/run` route and poll its
`/status/{jobId}` route. Use the RunPod API key on your application server.

```json
{
  "input": {
    "image_base64": "<base64 of a PNG, JPEG or WebP up to 3 MB>",
    "prompt": "The camera slowly moves forward.",
    "duration_seconds": 6.7,
    "fps": 24,
    "megapixels": 0.4
  }
}
```

Optional fields are `negative_prompt` and `seed`. The image determines the
aspect ratio. Duration rounds to a Wan-compatible frame count and the
response reports the resulting duration and frame count. Decode
`output.video_base64` as MP4. Inline MP4 results are limited to 6 MiB. If
the result is larger, reduce duration or resolution.

The root `install.sh` and port 8188 are for the regular Pod setup. The
Serverless worker does not use them for deployment or require an exposed port.
