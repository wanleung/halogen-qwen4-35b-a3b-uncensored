#!/usr/bin/env bash
# llama.cpp (GGUF Q4_K_M / Q8_0, with and without the MTP draft head) vs halogen (.hgn), one request at a time.
#
#   GGUF_DIR=... LLAMA_BIN=... MODELS=... ./bench/run_bench.sh
#
# GGUF_DIR : folder with the OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF files (main + mtp-*.gguf)
# LLAMA_BIN: llama.cpp build/bin, built with -DGGML_VULKAN=ON (tested at commit d26407674)
# MODELS   : folder with qwen4-35b-a3b-uncensored-ht4.hgn, the stock qwen4-35b-a3b-ht4.hgn, drafter and tokenizer/
# Stop other GPU users first for clean numbers.
set -u
GGUF_DIR=${GGUF_DIR:?set GGUF_DIR}; LLAMA_BIN=${LLAMA_BIN:?set LLAMA_BIN}; MODELS=${MODELS:?set MODELS}
IMG=${IMG:-ghcr.io/peonist-ai/halogen-flash-server:0.22.4}
OUT=${OUT:-results}
PY=${PY:-python3}
HERE=$(cd "$(dirname "$0")" && pwd)
VIDEO_GID=$(getent group video | cut -d: -f3); RENDER_GID=$(getent group render | cut -d: -f3)
mkdir -p "$OUT"

wait_up() { for _ in $(seq "$2"); do curl -sf "$1" >/dev/null 2>&1 && return 0; sleep 2; done; return 1; }
trap 'docker stop halogen-bench >/dev/null 2>&1' EXIT

# 1. llama-bench: raw prefill / generation
: > "$OUT/llama-bench.md"
for q in Q4_K_M Q8_0; do
  echo "## $q" >> "$OUT/llama-bench.md"
  "$LLAMA_BIN/llama-bench" -m "$GGUF_DIR/Qwen4-35B-A3B-Uncensored-$q.gguf" -ngl 99 -fa 1 -p 512,4096 -n 128 -r 3 \
    >> "$OUT/llama-bench.md" 2> "$OUT/llama-bench-$q.log"
done

# 2. llama-server, same prompts
for cfg in Q4_K_M Q8_0 Q4_K_M+mtp Q8_0+mtp; do
  q=${cfg%+mtp}; extra=()
  [ "$cfg" != "$q" ] && extra=(-md "$GGUF_DIR/mtp-Qwen4-35B-A3B-Uncensored-$q.gguf" --spec-type draft-mtp --spec-draft-n-max 3 -ngld 99)
  "$LLAMA_BIN/llama-server" -m "$GGUF_DIR/Qwen4-35B-A3B-Uncensored-$q.gguf" -ngl 99 -fa on -c 16384 --jinja "${extra[@]}" \
    --host 127.0.0.1 --port 8080 > "$OUT/llama-server-$cfg.log" 2>&1 &
  pid=$!
  if wait_up http://127.0.0.1:8080/health 300; then
    $PY -I "$HERE/api_bench.py" http://127.0.0.1:8080 "llama.cpp $cfg" --out "$OUT/results.jsonl"
  else echo "llama-server $cfg did not come up" >&2; fi
  kill $pid; wait $pid 2>/dev/null
done

# 3. halogen: uncensored and stock .hgn
for ck in qwen4-35b-a3b-uncensored-ht4 qwen4-35b-a3b-ht4; do
  docker run -d --name halogen-bench --rm -p 127.0.0.1:8731:8731 \
    --device /dev/kfd --device /dev/dri --group-add "$VIDEO_GID" --group-add "$RENDER_GID" \
    --ipc=host --ulimit memlock=-1:-1 -e HALOGEN_CHECKPOINT=/models/$ck.hgn \
    -v "$MODELS":/models:ro -v "$MODELS/tokenizer":/tokenizer:ro "$IMG" > /dev/null
  if wait_up http://127.0.0.1:8731/health 600; then
    $PY -I "$HERE/api_bench.py" http://127.0.0.1:8731 "halogen $ck" --model halogen-qwen4-35b-a3b --out "$OUT/results.jsonl"
  else echo "halogen $ck did not come up" >&2; fi
  docker stop halogen-bench > /dev/null 2>&1; sleep 5
done
