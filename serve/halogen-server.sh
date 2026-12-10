#!/usr/bin/env bash
# halogen server for Qwen4-35B-A3B-Uncensored (AMD Strix Halo).
#
#   ./halogen-server.sh start|stop|restart|status|logs   (manage it)
#   ./halogen-server.sh run                              (foreground; what the systemd unit runs)
#
# When the systemd user unit halogen-qwen4.service is installed, start/stop/restart go through systemctl
# and the settings come from the unit's Environment= lines (systemctl --user edit halogen-qwen4).
#
# Settings (environment):
#   PORT=8731        host port for the OpenAI/Anthropic-compatible API
#   BIND=0.0.0.0     host address to listen on (127.0.0.1 = this machine only)
#   VISION=0         1 = load the vision tower so requests can include images
#   KV_SLOTS=4       requests served at once
#   CTX=             longest request in tokens (HALOGEN_CTX; empty = halogen default 262144; Qwen4 native max 1048576)
#   KV_POOL=         KV pool positions shared by all slots (HALOGEN_KV_POOL_POSITIONS; empty = 2 x CTX, max 1048576;
#                    ~24 KiB each, so 524288 = ~12.6 GiB)
#   MODEL=qwen4-35b-a3b-uncensored-ht4   checkpoint name (qwen4-35b-a3b-ht4 = stock)
#   MODELS=/srv/models/qwen4/halogen     folder with the .hgn files and tokenizer/ (hf download --local-dir)
set -euo pipefail

NAME=halogen-qwen4
UNIT=halogen-qwen4.service
IMG=ghcr.io/peonist-ai/halogen-flash-server:0.22.4
MODELS=${MODELS:-/srv/models/qwen4/halogen}
PORT=${PORT:-8731}
BIND=${BIND:-0.0.0.0}
VISION=${VISION:-0}
KV_SLOTS=${KV_SLOTS:-4}
CTX=${CTX:-}
KV_POOL=${KV_POOL:-}
MODEL=${MODEL:-qwen4-35b-a3b-uncensored-ht4}

# Rootless podman (runc) cannot pass the GPU groups through, so use docker with the numeric video/render gids.
VIDEO_GID=$(getent group video | cut -d: -f3)
RENDER_GID=$(getent group render | cut -d: -f3)

have_unit() { systemctl --user cat "$UNIT" > /dev/null 2>&1; }
running() { docker ps --format '{{.Names}}' | grep -qx "$NAME"; }

docker_args() {
  args=(--name "$NAME" -p "$BIND:$PORT:8731"
    --device /dev/kfd --device /dev/dri --group-add "$VIDEO_GID" --group-add "$RENDER_GID"
    --ipc=host --ulimit memlock=-1:-1
    -e HALOGEN_CHECKPOINT="/models/$MODEL.hgn" -e HALOGEN_KV_SLOTS="$KV_SLOTS"
    -v "$MODELS":/models:ro -v "$MODELS/tokenizer":/tokenizer:ro)
  [ "$VISION" = 1 ] && args+=(-e HALOGEN_VISION_TOWER=1)
  [ -n "$CTX" ] && args+=(-e HALOGEN_CTX="$CTX")
  [ -n "$KV_POOL" ] && args+=(-e HALOGEN_KV_POOL_POSITIONS="$KV_POOL")
  return 0
}

preflight() {
  [ -f "$MODELS/$MODEL.hgn" ] || { echo "missing $MODELS/$MODEL.hgn" >&2; exit 1; }
  for _ in $(seq 60); do docker info > /dev/null 2>&1 && break; sleep 2; done   # docker may still be starting at boot
  docker rm -f "$NAME" > /dev/null 2>&1 || true   # clear a leftover container
}

wait_ready() {
  if have_unit; then echo -n "starting $UNIT "; else echo -n "starting $NAME ($MODEL, vision=$VISION) on $BIND:$PORT "; fi
  for _ in $(seq 300); do
    if curl -sf "http://127.0.0.1:$PORT/health" > /dev/null 2>&1; then echo " ready"; status; return 0; fi
    if have_unit; then
      systemctl --user is-active -q "$UNIT" || {
        echo " FAILED"; journalctl --user -u "$UNIT" -n 20 --no-pager; return 1; }
    elif ! running; then echo " FAILED (container exited)"; docker logs --tail 20 "$NAME"; return 1; fi
    echo -n .; sleep 2
  done
  echo " not ready after 10 min; see: $0 logs"; return 1
}

run() {   # foreground, for systemd
  preflight; docker_args
  exec docker run --rm "${args[@]}" "$IMG"
}

start() {
  if have_unit; then systemctl --user start "$UNIT"; wait_ready; return; fi
  if running; then echo "$NAME is already running"; status; return; fi
  preflight; docker_args
  docker run -d "${args[@]}" "$IMG" > /dev/null
  wait_ready
}

stop() {
  if have_unit; then systemctl --user stop "$UNIT"; fi
  docker stop "$NAME" > /dev/null 2>&1 || true; docker rm "$NAME" > /dev/null 2>&1 || true
  echo "stopped $NAME"
}

status() {
  have_unit && echo "$UNIT: $(systemctl --user is-active "$UNIT") ($(systemctl --user is-enabled "$UNIT") at boot)"
  if running; then
    echo "$NAME: running ($(docker inspect -f '{{.Config.Image}}' "$NAME"))"
    curl -s "http://127.0.0.1:$PORT/health" | python3 -I -c 'import json,sys
h=json.load(sys.stdin)
print(f"  status {h["status"]}  model id {h["model"]}  format {h["checkpoint_format"]}  context {h["context"]}")
print(f"  slots {h["slots"]}  in flight {h["in_flight"]}  queued {h["queued"]}  vision {h["vision"]["enabled"]}  drafter {h["drafter_default"]}")' \
      || echo "  /health not answering yet"
    echo "  API: http://$(hostname -I | awk '{print $1}'):$PORT/v1  (OpenAI and Anthropic compatible)"
  else echo "$NAME: not running"; fi
}

case "${1:-}" in
  run) run ;;
  start) start ;;
  stop) stop ;;
  restart) stop; sleep 3; start ;;
  status) status ;;
  logs) if have_unit; then journalctl --user -u "$UNIT" -f; else docker logs -f "$NAME"; fi ;;
  *) echo "usage: $0 start|stop|restart|status|logs|run"; exit 2 ;;
esac
