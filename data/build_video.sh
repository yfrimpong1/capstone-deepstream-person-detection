#!/usr/bin/env bash
#
# Step 2 (part 2) — Assemble the downloaded JPEG frame sequence into an .mp4.
#
# DeepStream's file source expects a video file, not loose frames, so ffmpeg
# stitches the MOT Challenge frames into data/input.mp4 (H.264).
#
# This script needs NO GPU — it is part of Phase A.
#
set -euo pipefail

SEQUENCE="${SEQUENCE:-MOT16-04}"
# MOT16-04 native frame rate is 30 fps (see seqinfo.ini in the MOT archive).
FPS="${FPS:-30}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAME_DIR="${SCRIPT_DIR}/raw/${SEQUENCE}"
OUT="${SCRIPT_DIR}/input.mp4"

if [[ ! -d "${FRAME_DIR}" ]]; then
  echo "ERROR: frame directory ${FRAME_DIR} not found."
  echo "       Run download_dataset.sh first."
  exit 1
fi

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ERROR: ffmpeg is not installed. Install it (apt-get install -y ffmpeg)."
  exit 1
fi

echo "==> Building ${OUT} from ${FRAME_DIR} at ${FPS} fps ..."
# MOT frames are named 000001.jpg, 000002.jpg, ... (6-digit, 1-based).
ffmpeg -y \
  -framerate "${FPS}" \
  -start_number 1 \
  -i "${FRAME_DIR}/%06d.jpg" \
  -c:v libx264 -pix_fmt yuv420p -preset medium -crf 18 \
  "${OUT}"

echo "==> Done. Pipeline input video: ${OUT}"
ffprobe -v error -show_entries format=duration,size -show_entries stream=width,height,nb_frames \
  -of default=noprint_wrappers=1 "${OUT}" || true
