#!/usr/bin/env bash
#
# Step 3 — Download the pretrained PeopleNet model from NGC.
#
# PeopleNet detects Person / Bag / Face. We use the "deployable" pruned +
# quantized variant, which ships with an INT8 calibration cache so it can be
# turned into a fast TensorRT engine in Step 4.
#
# This script needs NO GPU — it is part of Phase A.
#
# Prerequisites:
#   * A free NGC account: https://ngc.nvidia.com
#   * An NGC API key, configured once via:  ngc config set
#     (the key lets the ngc CLI / wget download model files)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${SCRIPT_DIR}/peoplenet"
mkdir -p "${DEST}"

# PeopleNet deployable model on NGC. Pin a version for reproducibility.
NGC_MODEL="${NGC_MODEL:-nvidia/tao/peoplenet:deployable_quantized_v2.6.1}"

echo "==> Downloading PeopleNet: ${NGC_MODEL}"
echo "    Destination: ${DEST}"

if command -v ngc >/dev/null 2>&1; then
  ngc registry model download-version "${NGC_MODEL}" --dest "${DEST}"
  # The CLI creates a versioned subfolder; flatten it for predictable paths.
  VERSIONED_DIR="$(find "${DEST}" -maxdepth 1 -type d -name 'peoplenet_v*' | head -n1 || true)"
  if [[ -n "${VERSIONED_DIR}" ]]; then
    cp -n "${VERSIONED_DIR}"/* "${DEST}/" 2>/dev/null || true
  fi
else
  echo "ERROR: the 'ngc' CLI is not installed."
  echo "       Install it from https://ngc.nvidia.com/setup/installers/cli"
  echo "       or download the model files manually from the NGC web UI into:"
  echo "       ${DEST}"
  exit 1
fi

echo
echo "==> Expected files in ${DEST}:"
echo "      resnet34_peoplenet_int8.onnx   (or .etlt)   - the model"
echo "      resnet34_peoplenet_int8.txt    (or cal.bin) - INT8 calibration cache"
echo "      labels.txt                                  - class names"
ls -la "${DEST}" || true

echo
echo "==> Done. Next (Phase B, GPU on): scripts/convert_tensorrt.sh"
