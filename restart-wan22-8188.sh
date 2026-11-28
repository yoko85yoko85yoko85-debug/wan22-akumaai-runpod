#!/usr/bin/env bash
# Restart Wan22 ComfyUI on port 8188 (RunPod runpod-slim template).
# The template owns 8188 with a password proxy + a restart loop that
# respawns the proxy 5s after it is killed, so killing the proxy alone
# does not free the port. This script kills the restart loop first,
# then the proxy, then any running Wan22 ComfyUI, then starts Wan22.
# Usage (Jupyter Terminal, after a Pod restart):
#   bash /opt/wan22-akumaai/restart-wan22-8188.sh
set -euo pipefail
WAN22_DIR="${WAN22_DIR:-/opt/wan22-akumaai}"
PORT="${WAN22_PORT:-8188}"
# 1. Stop a running Wan22 ComfyUI, if any.
if [[ -f "$WAN22_DIR/comfyui.pid" ]]; then
  kill "$(cat "$WAN22_DIR/comfyui.pid")" 2>/dev/null || true
fi
pkill -f "$WAN22_DIR/ComfyUI/main.py" 2>/dev/null || true
sleep 2
# 2. Stop the template's auth-proxy restart loop first, then the proxy.
#    The proxy's parent is the loop (a /bin/bash /start.sh subshell).
PROXY_PID="$(pgrep -f '/opt/comfyui-auth-proxy/auth_proxy.py' | head -n 1 || true)"
if [[ -n "$PROXY_PID" ]]; then
  LOOP_PID="$(ps -o ppid= -p "$PROXY_PID" | tr -d ' ' || true)"
  if [[ -n "$LOOP_PID" ]] && [[ "$LOOP_PID" != "1" ]]; then
    kill "$LOOP_PID" 2>/dev/null || true
  fi
  kill "$PROXY_PID" 2>/dev/null || true
  echo "Stopped template auth proxy (pid $PROXY_PID, loop $LOOP_PID)."
else
  echo "Template auth proxy is not running."
fi
# 3. Wait until the port is actually free (up to 15s).
for i in $(seq 1 15); do
  if ! python3 -c "import socket; s=socket.socket(); s.settimeout(1); exit(s.connect_ex(('127.0.0.1', $PORT)))" 2>/dev/null; then
    echo "Port $PORT is free."
    break
  fi
  if [[ "$i" = "15" ]]; then echo "ERROR: port $PORT is still in use after 15s."; exit 1; fi
  sleep 1
done
# 4. Start Wan22 ComfyUI on 8188.
WAN22_PORT="$PORT" bash "$WAN22_DIR/start-comfyui.sh"
