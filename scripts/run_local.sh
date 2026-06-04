#!/usr/bin/env bash
#
# Run the pipeline in EMBEDDED-INFERENCE mode (nvinfer, no Triton).
# This is the simple default path. Step 6.
#
# Builds the container image (if needed) and runs deepstream-app, writing the
# annotated demo video and event log into ./output on the host.
#
# Requires a GPU (Phase B).
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_DIR}"

IMAGE="deepstream-person-ai"

# ---- preflight --------------------------------------------------------------
if [[ ! -f "data/input.mp4" ]]; then
  echo "ERROR: data/input.mp4 missing. Run download_dataset.sh + build_video.sh."
  exit 1
fi
if [[ ! -f "models/peoplenet.engine" ]]; then
  echo "WARNING: models/peoplenet.engine missing."
  echo "         nvinfer will try to build it from the ONNX file on first run"
  echo "         (slower start). Or run scripts/convert_tensorrt.sh first."
fi

echo "==> Building image ${IMAGE} ..."
docker build -f docker/Dockerfile -t "${IMAGE}" .

echo "==> Running pipeline (embedded nvinfer) ..."
mkdir -p output
docker run --gpus all --rm \
  -v "${PROJECT_DIR}/output:/opt/capstone/output" \
  "${IMAGE}" \
  2>&1 | tee output/run_local.log

echo
echo "==> Done."
echo "    Annotated video : output/result.mp4"
echo "    Run log         : output/run_local.log"
