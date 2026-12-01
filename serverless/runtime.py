"""Lazy ComfyUI runtime. Importing this file never starts GPU work or downloads."""
import base64
import io
import uuid
import warnings
from collections import deque
import re
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

HERE = Path(__file__).resolve().parent
VERSION = 'wan22-akumaai-i2v-v1'
COMFY_DIR = Path(os.environ.get('COMFY_DIR', '/opt/ComfyUI'))
MODEL_ROOT = Path(os.environ.get('MODEL_ROOT', '/models'))
API = 'http://127.0.0.1:8188'
LOCK = threading.Lock()
process = None
phase = 'registered'
engine_log = deque(maxlen=100)


def safe_text(value):
    text = str(value)
    for key, secret in os.environ.items():
        if any(part in key.upper() for part in ('TOKEN', 'SECRET', 'PASSWORD', 'API_KEY', 'AUTHORIZATION')) and len(secret) >= 4:
            text = text.replace(secret, '[redacted]')
    text = re.sub(r'(?:hf_|rpa_|ghp_)[A-Za-z0-9_-]+', '[redacted-token]', text)
    text = re.sub(r'(?i)(Bearer\s+)[^\s]+', r'\1[redacted]', text)
    text = re.sub(r'https?://[^\s]+', '[url omitted]', text)
    return text[-12000:]


def capture_engine(stream):
    try:
        for line in stream:
            cleaned = safe_text(line.rstrip())
            engine_log.append(cleaned)
            print('[ComfyUI] ' + cleaned, flush=True)
    finally:
        stream.close()


def diagnostic_error(error):
    return {'error_type': type(error).__name__, 'phase': phase,
            'detail': safe_text(error), 'engine_log_tail': safe_text('\n'.join(list(engine_log)[-40:])),
            'worker_version': VERSION}


def load_manifest():
    return json.loads((HERE / 'models.json').read_text())


def validate(p):
    if not isinstance(p, dict) or set(p) - {
        'prompt', 'negative_prompt', 'image_base64', 'duration_seconds', 'fps',
        'megapixels', 'seed', 'diagnose',
    }:
        raise ValueError('Unsupported input fields')
    if p.get('diagnose') is True:
        return {'diagnose': True}
    prompt = p.get('prompt', '')
    negative = p.get('negative_prompt', '')
    if not isinstance(prompt, str) or not 1 <= len(prompt.strip()) <= 3000:
        raise ValueError('prompt must contain 1–3000 characters')
    if not isinstance(negative, str) or len(negative) > 3000:
        raise ValueError('negative_prompt must be no more than 3000 characters')
    fps = p.get('fps', 24)
    seconds = p.get('duration_seconds', 6.7)
    megapixels = p.get('megapixels', 0.4)
    seed = p.get('seed', 321652652)
    if type(fps) is not int or not 1 <= fps <= 60:
        raise ValueError('fps must be an integer between 1 and 60')
    if type(seconds) not in (int, float) or not 0 < seconds <= 20:
        raise ValueError('duration_seconds must be greater than 0 and at most 20')
    if type(megapixels) not in (int, float) or not 0.05 <= megapixels <= 1:
        raise ValueError('megapixels must be between 0.05 and 1')
    if type(seed) is not int or not 0 <= seed < 2**64:
        raise ValueError('seed must be an unsigned 64-bit integer')
    frames = 4 * max(1, round(seconds * fps / 4)) + 1
    return dict(prompt=prompt.strip(), negative_prompt=negative, fps=fps,
                duration_seconds=frames/fps, num_frames=frames,
                megapixels=megapixels, seed=seed, _source_png=normalize_source(p.get('image_base64')))


def normalize_source(encoded):
    from PIL import Image, ImageOps
    if not isinstance(encoded, str) or not 1 <= len(encoded) <= 4_000_000:
        raise ValueError('image_base64 is required and must contain an image of at most 3 MB')
    raw = base64.b64decode(encoded, validate=True)
    with warnings.catch_warnings():
        warnings.simplefilter('error', Image.DecompressionBombWarning)
        with Image.open(io.BytesIO(raw)) as original:
            if original.format not in ('PNG', 'JPEG', 'WEBP') or original.width * original.height > 20_000_000:
                raise ValueError('Source must be PNG/JPEG/WEBP and at most 20 million pixels')
            image = ImageOps.exif_transpose(original).convert('RGB')
    buffer = io.BytesIO()
    image.save(buffer, format='PNG')
    return buffer.getvalue()


def load_graph():
    return json.loads((HERE / 'workflow_api.json').read_text())


def graph(p, source_filename):
    g = load_graph()
    g['106']['inputs']['image'] = source_filename
    g['6']['inputs']['text'] = p['prompt']
    g['7']['inputs']['text'] = p['negative_prompt']
    g['107']['inputs']['length'] = p['num_frames']
    g['130']['inputs']['megapixels'] = p['megapixels']
    for node in ('57', '58'):
        g[node]['inputs']['noise_seed'] = p['seed']
    g['99']['inputs'].update(frame_rate=p['fps'], filename_prefix='jobs/' + uuid.uuid4().hex + '/video')
    return g


def valid_weights(path, minimum):
    try:
        size = path.stat().st_size
        with path.open('rb') as stream:
            header_size = int.from_bytes(stream.read(8), 'little')
            if size < minimum or not 2 <= header_size <= min(size - 8, 100_000_000):
                return False
            header = json.loads(stream.read(header_size))
        offsets = [entry['data_offsets'][1] for name, entry in header.items() if name != '__metadata__']
        return bool(offsets) and max(offsets) == size - header_size - 8
    except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError):
        return False


def ensure_models():
    MODEL_ROOT.mkdir(parents=True, exist_ok=True)
    entries = load_manifest()['models']
    pending = [m for m in entries if not valid_weights(
        MODEL_ROOT / m['folder'] / m['filename'], m['min_bytes'])]
    if pending and shutil.disk_usage(MODEL_ROOT).free < sum(m['min_bytes'] for m in pending) + 8 * 1024**3:
        raise RuntimeError('Insufficient container disk space for model downloads')
    for model in entries:
        name, folder = model['filename'], model['folder']
        path = MODEL_ROOT / folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if model in pending:
            print('Downloading model: ' + name, flush=True)
            temporary = path.with_suffix('.part')
            command = ['curl', '-fLsS', '--retry', '3', '--connect-timeout', '30',
                       '--output', str(temporary), model['url']]
            token = os.environ.get('CIVITAI_TOKEN') if model['url'].startswith('https://civitai.com/') else None
            config = None
            if token:
                command[1:1] = ['--config', '-']
                config = 'header = ' + json.dumps('Authorization: Bearer ' + token) + '\n'
            try:
                subprocess.run(command, input=config, text=True, check=True)
                if not valid_weights(temporary, model['min_bytes']):
                    raise RuntimeError('Invalid or incomplete safetensors: ' + name)
                temporary.replace(path)
            finally:
                temporary.unlink(missing_ok=True)
        target = COMFY_DIR / 'models' / folder / name
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.is_symlink() and target.resolve() == path.resolve():
            continue
        if target.exists() or target.is_symlink():
            raise RuntimeError('Unexpected model destination: ' + str(target))
        target.symlink_to(path.resolve())


def call(path, payload=None, timeout=15):
    req = urllib.request.Request(API + path,
        data=json.dumps(payload).encode() if payload is not None else None,
        headers={'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=timeout) as response:
        raw = response.read()
        return json.loads(raw) if raw.strip() else {}


def ready():
    global process, phase
    if process is not None:
        if process.poll() is None:
            return
        # A new user request may start a fresh engine; never retry a submitted job.
        process = None
    try:
        phase = 'model_download_or_verification'
        ensure_models()
        phase = 'comfy_startup'
        process = subprocess.Popen([sys.executable, str(COMFY_DIR / 'main.py'), '--listen', '127.0.0.1',
                    '--port', '8188', '--disable-auto-launch', '--disable-metadata'], cwd=COMFY_DIR,
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding='utf-8', errors='replace', bufsize=1)
        threading.Thread(target=capture_engine, args=(process.stdout,), daemon=True).start()
        deadline = time.monotonic() + 240
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError('ComfyUI failed to start; see container logs')
            try:
                info = call('/object_info')
                missing = {node['class_type'] for node in load_graph().values()} | {'LoadImage'}
                missing -= set(info)
                if missing:
                    raise RuntimeError('Required nodes missing: ' + ', '.join(sorted(missing)))
                phase = 'ready'
                return
            except (urllib.error.URLError, TimeoutError):
                time.sleep(1)
        raise RuntimeError('ComfyUI startup timed out')
    except Exception:
        if process is not None and process.poll() is None:
            process.terminate()
        raise


def generate(p):
    source = None
    try:
        if '_source_png' in p:
            ready()
            folder = COMFY_DIR / 'input'
            folder.mkdir(parents=True, exist_ok=True)
            source = folder / ('wan22_' + uuid.uuid4().hex + '.png')
            source.write_bytes(p['_source_png'])
        return execute(p, source.name if source else None)
    finally:
        if source is not None:
            source.unlink(missing_ok=True)


def execute(p, source_filename=None):
    global phase
    ready()
    phase = 'workflow_submission'
    workflow = graph(p, source_filename)
    response = call('/prompt', {'prompt': workflow})
    if response.get('node_errors') or not response.get('prompt_id'):
        raise RuntimeError('Workflow rejected: ' + json.dumps(response.get('node_errors', {})))
    phase = 'inference'
    prompt_id = response['prompt_id']
    deadline = time.monotonic() + 900
    try:
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError('ComfyUI exited during generation')
            item = call('/history/' + prompt_id).get(prompt_id)
            if item:
                if item.get('status', {}).get('status_str') == 'error':
                    messages = item.get('status', {}).get('messages', [])
                    detail = next((m[1].get('exception_message', '') for m in reversed(messages) if isinstance(m, list) and len(m) > 1 and m[0] == 'execution_error' and isinstance(m[1], dict)), '')
                    raise RuntimeError('ComfyUI execution failed: ' + safe_text(detail))
                images = item.get('outputs', {}).get('99', {}).get('gifs', [])
                if images:
                    phase = 'output_read'
                    image = images[0]
                    base = (COMFY_DIR / 'output').resolve()
                    file = (base / image.get('subfolder', '') / image['filename']).resolve()
                    expected = (base / Path(workflow['99']['inputs']['filename_prefix']).parent).resolve()
                    if not file.is_relative_to(expected) or file.suffix.lower() != '.mp4' or file.stat().st_size > 6 * 1024**2:
                        raise RuntimeError('Invalid video output or MP4 exceeds 6 MiB; shorten duration or reduce resolution')
                    try:
                        encoded = base64.b64encode(file.read_bytes()).decode()
                    finally:
                        file.unlink(missing_ok=True)
                        try:
                            file.parent.rmdir()
                        except OSError:
                            pass
                    phase = 'output_cleanup'
                    try:
                        call('/history', {'delete': [prompt_id]})
                    except Exception as cleanup_error:
                        # A housekeeping error must not discard an already generated image.
                        print('History cleanup warning: ' + safe_text(cleanup_error), flush=True)
                    phase = 'ready'
                    return {'video_base64': encoded, 'mime_type': 'video/mp4', 'mode': 'wan22_i2v',
                            'worker_version': VERSION,
                            **{key: p[key] for key in ('fps', 'megapixels', 'seed', 'num_frames', 'duration_seconds')}}
            time.sleep(1)
        raise TimeoutError('Generation timed out')
    except Exception:
        # Avoid leaving an unobserved GPU task running after returning an error.
        process.terminate()
        try:
            process.wait(timeout=15)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=10)
        raise
    finally:
        output_dir = (COMFY_DIR / 'output' / Path(workflow['99']['inputs']['filename_prefix']).parent).resolve()
        if output_dir.is_relative_to((COMFY_DIR / 'output' / 'jobs').resolve()):
            shutil.rmtree(output_dir, ignore_errors=True)


def diagnose():
    manifest = load_manifest()
    return {'ok': True, 'worker_version': VERSION, 'engine_running': process is not None and process.poll() is None,
            'downloads_started_by_diagnostic': False, 'minimum_model_bytes': sum(m['min_bytes'] for m in manifest['models']),
            'model_files': [m['filename'] for m in manifest['models']], 'gpu_inference_verified': False}


if __name__ == '__main__':
    assert '--check' in sys.argv
    workflow = load_graph()
    models = {m['filename'] for m in load_manifest()['models']}
    assert all(value in models for node in workflow.values() for key, value in node['inputs'].items()
               if key in ('unet_name', 'lora_name', 'vae_name', 'clip_name'))
    assert workflow['99']['class_type'] == 'VHS_VideoCombine'
    print('BUILD_SMOKE_OK: workflow and model manifest; no weights downloaded')
