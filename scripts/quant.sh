#!/usr/bin/env bash
# Build qwen4-35b-a3b-uncensored-ht4.hgn from the BF16 uncensored weights with `halogen quant`.
#
#   MODELS=~/halogen-models-qwen4 WORK=~/qwen4-work ./scripts/quant.sh
#
# To build your own edit instead (e.g. a merged model saved by the heretic fork), point SOURCE at its BF16
# safetensors folder (with config.json) and pick a NAME:
#
#   SOURCE=~/heretic-out/qwen4 NAME=qwen4-35b-a3b-heretic-ht4 ./scripts/quant.sh
#
# Needs: an AMD Strix Halo (gfx1151) host, docker, the `hf` CLI, python3 with pyarrow, ~250 GB free disk.
# About 1.5-2 h on the GPU (97 min measured on a Ryzen AI Max+ 395).
set -euo pipefail
MODELS=${MODELS:-$HOME/halogen-models-qwen4}   # halogen's published Qwen4 files (the quant reference); output lands here
WORK=${WORK:-$HOME/qwen4-work}                 # BF16 weights + calibration text
IMG=${IMG:-ghcr.io/peonist-ai/halogen-flash-server:0.22.4}
SOURCE=${SOURCE:-}                             # local BF16 folder; empty = download OpenUncensored's weights
NAME=${NAME:-qwen4-35b-a3b-uncensored-ht4}     # output checkpoint name (NAME.hgn, NAME-ngram.hgn)
HERE=$(cd "$(dirname "$0")" && pwd)

# Rootless podman with the runc runtime ignores `--group-add keep-groups`, so the container cannot open
# /dev/kfd. Docker with the host's numeric video/render group ids works.
VIDEO_GID=$(getent group video | cut -d: -f3)
RENDER_GID=$(getent group render | cut -d: -f3)

mkdir -p "$MODELS" "$WORK/calib"
hf download peonist-ai/halogen-qwen4-35b-a3b-ht4 --local-dir "$MODELS"
if [ -z "$SOURCE" ]; then
  hf download OpenUncensored/Qwen4-35B-A3B-Uncensored --local-dir "$WORK/bf16"
  SOURCE=$WORK/bf16
fi
[ -f "$SOURCE/config.json" ] || { echo "no config.json in $SOURCE" >&2; exit 1; }

# Calibration: ~280k tokens of general multi-turn chat (UltraChat 200k, test_sft split).
hf download HuggingFaceH4/ultrachat_200k --repo-type dataset --include "data/test_sft-*.parquet" --local-dir "$WORK/calib/src"
python3 -I "$HERE/make_calibration.py" "$WORK"/calib/src/data/test_sft-*.parquet "$WORK/calib/ultrachat-calib.jsonl"

docker run --rm --device /dev/kfd --device /dev/dri --group-add "$VIDEO_GID" --group-add "$RENDER_GID" \
  --ipc=host --ulimit memlock=-1:-1 \
  -v "$SOURCE":/finetune:ro -v "$WORK/calib":/calib:ro -v "$MODELS":/models \
  "$IMG" halogen quant /finetune --text /calib/ultrachat-calib.jsonl --models /models \
  --name "$NAME" --yes

docker run --rm --device /dev/kfd --device /dev/dri --group-add "$VIDEO_GID" --group-add "$RENDER_GID" \
  --ipc=host --ulimit memlock=-1:-1 -v "$MODELS":/models \
  "$IMG" halogen verify "/models/$NAME.hgn" --models /models \
  --base /models/qwen4-35b-a3b-ht4.hgn --measure --yes
