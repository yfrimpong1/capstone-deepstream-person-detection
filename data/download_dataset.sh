#!/usr/bin/env bash
#
# Step 2 (part 1) — Download a public pedestrian video sequence.
#
# Uses the MOT Challenge dataset (https://motchallenge.net), which is free and
# license-clear. MOT sequences ship as numbered JPEG frames; build_video.sh
# turns the frames into an .mp4 afterwards.
#
# This script needs NO GPU — it is part of Phase A.
#
set -euo pipefail

# ---- configurable -----------------------------------------------------------
# MOT16 is a small, openly downloadable pedestrian set. MOT16-04 is a busy
# elevated street scene — ideal for restricted-zone person detection.
SEQUENCE="${SEQUENCE:-MOT16-04}"
DATASET_URL="${DATASET_URL:-https://motchallenge.net/data/MOT16.zip}"
# -----------------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAW_DIR="${SCRIPT_DIR}/raw"
mkdir -p "${RAW_DIR}"

echo "==> Target sequence: ${SEQUENCE}"

if [[ -d "${RAW_DIR}/${SEQUENCE}" ]]; then
  echo "==> ${SEQUENCE} already present at ${RAW_DIR}/${SEQUENCE} — skipping download."
  exit 0
fi

echo "==> Downloading MOT16 archive (~1.9 GB) ..."
echo "    If this is too large or the link is unavailable, see the fallback note"
echo "    in README.md (use DeepStream's bundled sample_1080p_h264.mp4 instead)."

cd "${RAW_DIR}"
if command -v wget >/dev/null 2>&1; then
  wget -c "${DATASET_URL}" -O MOT16.zip
else
  curl -L -C - "${DATASET_URL}" -o MOT16.zip
fi

echo "==> Extracting only the ${SEQUENCE} frames ..."
# MOT16 zip layout: train/<SEQ>/img1/000001.jpg ...
unzip -o MOT16.zip "train/${SEQUENCE}/img1/*" -d MOT16_extracted
mkdir -p "${SEQUENCE}"
cp "MOT16_extracted/train/${SEQUENCE}/img1/"*.jpg "${SEQUENCE}/"

echo "==> Done. Frames in: ${RAW_DIR}/${SEQUENCE}"
echo "==> Next: run build_video.sh to assemble data/input.mp4"
