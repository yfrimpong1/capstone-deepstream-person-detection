#!/usr/bin/env bash
#
# Run the pipeline in TRITON mode — inference served by a separate Triton
# Inference Server, with DeepStream as a gRPC client. Step 7.
#
# Brings up both services via docker compose:
#   triton      -> serves PeopleNet from models/triton_repo/
#   deepstream  -> runs deepstream_app_config_triton.txt (nvinferserver)
#
# Requires a GPU (Phase B).
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_DIR}"

ENGINE="models/peoplenet.engine"
TRITON_MODEL="models/triton_repo/peoplenet/1/model.plan"

# ---- preflight --------------------------------------------------------------
if [[ ! -f "${ENGINE}" ]]; then
  echo "ERROR: ${ENGINE} missing. Run scripts/convert_tensorrt.sh first."
  exit 1
fi

# Triton's TensorRT backend expects the engine as <version>/model.plan.
echo "==> Staging engine into the Triton model repository ..."
cp "${ENGINE}" "${TRITON_MODEL}"
cp models/peoplenet_labels.txt models/triton_repo/peoplenet/1/labels.txt

echo "==> Starting Triton + DeepStream via docker compose ..."
mkdir -p output
docker compose -f docker/docker-compose.yml up --build --abort-on-container-exit \
  2>&1 | tee output/run_triton.log

echo "==> Tearing down containers ..."
docker compose -f docker/docker-compose.yml down

echo
echo "==> Done."
echo "    Annotated video : output/result_triton.mp4"
echo "    Run log         : output/run_triton.log"
