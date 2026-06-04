#!/usr/bin/env bash
#
# Bundle the three graded deliverables into one zip for submission.
#
#   Deliverable 1 — Project Report      : docs/project_report.docx (+ .md, + diagram)
#   Deliverable 2 — Deployment Pipeline : configs/, docker/, scripts/, models/, README.md
#   Deliverable 3 — Demo Video          : output/result.mp4
#
# The internal planning docs (TECH_STACK_RATIONALE.md, docs/PHASE_B_CHECKLIST.md)
# are explicitly EXCLUDED — they are not deliverables.
#
# Usage:   bash scripts/package_submission.sh
# Output:  capstone_submission_<YYYY-MM-DD>.zip in the project root
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_DIR}"

STAMP="$(date +%Y-%m-%d)"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

ZIP_NAME="capstone_submission_${STAMP}.zip"
ZIP_PATH="${PROJECT_DIR}/${ZIP_NAME}"
SUB_ROOT="${STAGE}/capstone_track1_video_surveillance"
mkdir -p "${SUB_ROOT}"

echo "==> Staging deliverables in ${SUB_ROOT}"

# ---- Deliverable 1: Project Report -----------------------------------------
mkdir -p "${SUB_ROOT}/report"
if [[ -f docs/project_report.docx ]]; then
  cp docs/project_report.docx "${SUB_ROOT}/report/"
else
  echo "WARNING: docs/project_report.docx missing. Run the DOCX export first."
fi
cp docs/project_report.md  "${SUB_ROOT}/report/" 2>/dev/null || true
cp docs/architecture.png   "${SUB_ROOT}/report/" 2>/dev/null || true
cp docs/architecture.svg   "${SUB_ROOT}/report/" 2>/dev/null || true
cp docs/01_use_case.md     "${SUB_ROOT}/report/" 2>/dev/null || true
cp docs/architecture.md    "${SUB_ROOT}/report/" 2>/dev/null || true
cp docs/monitoring.md      "${SUB_ROOT}/report/" 2>/dev/null || true

# ---- Deliverable 2: Deployment Pipeline ------------------------------------
mkdir -p "${SUB_ROOT}/deployment_pipeline"
cp -R configs   "${SUB_ROOT}/deployment_pipeline/"
cp -R docker    "${SUB_ROOT}/deployment_pipeline/"
cp -R scripts   "${SUB_ROOT}/deployment_pipeline/"
# Models: ship the small text files only, not the large engine / downloaded weights.
mkdir -p "${SUB_ROOT}/deployment_pipeline/models"
cp models/download_peoplenet.sh        "${SUB_ROOT}/deployment_pipeline/models/"
cp models/peoplenet_labels.txt         "${SUB_ROOT}/deployment_pipeline/models/" 2>/dev/null || true
mkdir -p "${SUB_ROOT}/deployment_pipeline/models/triton_repo/peoplenet/1"
cp models/triton_repo/peoplenet/config.pbtxt \
   "${SUB_ROOT}/deployment_pipeline/models/triton_repo/peoplenet/" 2>/dev/null || true
cp models/triton_repo/peoplenet/1/.gitkeep \
   "${SUB_ROOT}/deployment_pipeline/models/triton_repo/peoplenet/1/" 2>/dev/null || true
cp README.md      "${SUB_ROOT}/deployment_pipeline/"
cp .gitignore     "${SUB_ROOT}/deployment_pipeline/" 2>/dev/null || true
cp .dockerignore  "${SUB_ROOT}/deployment_pipeline/" 2>/dev/null || true

# ---- Deliverable 3: Demo Video ---------------------------------------------
mkdir -p "${SUB_ROOT}/demo_video"
if [[ -f output/result.mp4 ]]; then
  cp output/result.mp4 "${SUB_ROOT}/demo_video/"
else
  echo "WARNING: output/result.mp4 missing — Phase B has not run yet."
  cat > "${SUB_ROOT}/demo_video/README_PLACEHOLDER.txt" <<'EOF'
The demo video output/result.mp4 has not been produced yet.

It is generated automatically during Phase B on the EC2 g4dn instance by:
  bash scripts/run_local.sh
After the run, copy the file into this folder and re-run
scripts/package_submission.sh.
EOF
fi
if [[ -f output/result_triton.mp4 ]]; then
  cp output/result_triton.mp4 "${SUB_ROOT}/demo_video/"
fi
if [[ -f output/run_local.log ]]; then
  cp output/run_local.log "${SUB_ROOT}/demo_video/"
fi

# ---- Top-level manifest ----------------------------------------------------
cat > "${SUB_ROOT}/MANIFEST.txt" <<EOF
Capstone Track 1 — Video Surveillance with DeepStream
Submission generated: ${STAMP}

Contents:
  report/               Deliverable 1 — Project Report (DOCX + supporting docs).
  deployment_pipeline/  Deliverable 2 — Configs, Docker, scripts, model repo, README.
  demo_video/           Deliverable 3 — Annotated demo video + run log.

Not included (intentionally):
  TECH_STACK_RATIONALE.md   — internal planning doc, not graded.
  docs/PHASE_B_CHECKLIST.md — internal launch checklist, not graded.
  data/raw/, data/input.mp4 — large MOT16 dataset, downloaded on demand.
  models/peoplenet/, models/peoplenet.engine — downloaded / built on the EC2 instance.
EOF

# ---- Zip ------------------------------------------------------------------
echo "==> Building ${ZIP_NAME} ..."
(cd "${STAGE}" && zip -qr "${ZIP_PATH}" "$(basename "${SUB_ROOT}")")

echo "==> Done. Submission bundle:"
ls -lh "${ZIP_PATH}"
echo
echo "    Inspect:  unzip -l \"${ZIP_PATH}\""
