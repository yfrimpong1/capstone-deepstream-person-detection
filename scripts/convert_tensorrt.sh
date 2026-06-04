#!/usr/bin/env bash
#
# Step 4 — Optimize PeopleNet into a TensorRT engine.
#
# Converting the model to a TensorRT .engine reduces inference latency and
# memory. We build an INT8 engine using PeopleNet's calibration cache, with an
# FP16 fallback for any layers that cannot run in INT8.
#
# This script REQUIRES A GPU — it is Phase B. Run it inside the DeepStream
# container on the EC2 g4dn instance.
#
# PeopleNet ships either as ONNX or as an encrypted .etlt file; this script
# handles whichever is present:
#   * .onnx  -> trtexec
#   * .etlt  -> tao-converter   (tao-converter replaces the deprecated
#                                tlt-converter named in the assignment PDF)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
MODEL_DIR="${PROJECT_DIR}/models/peoplenet"
ENGINE_OUT="${PROJECT_DIR}/models/peoplenet.engine"

# PeopleNet input geometry (NCHW): 3 channels, 544 high, 960 wide.
INPUT_DIMS="3,544,960"
# Detector head output layers (DetectNet_v2 architecture).
OUTPUT_LAYERS="output_bbox/BiasAdd,output_cov/Sigmoid"
# Decryption key for .etlt models — PeopleNet's public key is "tlt_encode".
ETLT_KEY="${ETLT_KEY:-tlt_encode}"

echo "==> Verifying GPU is available ..."
nvidia-smi -L

ONNX_FILE="$(find "${MODEL_DIR}" -maxdepth 1 -name '*.onnx' | head -n1 || true)"
ETLT_FILE="$(find "${MODEL_DIR}" -maxdepth 1 -name '*.etlt' | head -n1 || true)"
CAL_FILE="$(find "${MODEL_DIR}" -maxdepth 1 \( -name '*int8*.txt' -o -name '*cal*.bin' \) | head -n1 || true)"

if [[ -n "${ONNX_FILE}" ]]; then
  echo "==> Found ONNX model: ${ONNX_FILE}"
  echo "==> Building INT8 engine with trtexec ..."
  CAL_ARG=""
  if [[ -n "${CAL_FILE}" ]]; then
    CAL_ARG="--int8 --calib=${CAL_FILE}"
  else
    echo "    (no calibration cache found - falling back to FP16 only)"
  fi
  trtexec \
    --onnx="${ONNX_FILE}" \
    --saveEngine="${ENGINE_OUT}" \
    --fp16 ${CAL_ARG} \
    --workspace=4096

elif [[ -n "${ETLT_FILE}" ]]; then
  echo "==> Found ETLT model: ${ETLT_FILE}"
  echo "==> Building INT8 engine with tao-converter ..."
  if [[ -z "${CAL_FILE}" ]]; then
    echo "ERROR: INT8 conversion of an .etlt needs a calibration cache; none found."
    exit 1
  fi
  tao-converter "${ETLT_FILE}" \
    -k "${ETLT_KEY}" \
    -d "${INPUT_DIMS}" \
    -o "${OUTPUT_LAYERS}" \
    -c "${CAL_FILE}" \
    -t int8 \
    -m 4 \
    -e "${ENGINE_OUT}"
else
  echo "ERROR: no .onnx or .etlt model found in ${MODEL_DIR}."
  echo "       Run models/download_peoplenet.sh first."
  exit 1
fi

echo
echo "==> Engine built: ${ENGINE_OUT}"
echo "==> Inspecting engine I/O ..."
trtexec --loadEngine="${ENGINE_OUT}" --verbose 2>&1 | grep -E 'Input|Output|Bindings' || true

echo
echo "==> Done. The DeepStream nvinfer config points at this engine file."
