#!/usr/bin/env bash
#
# Step 8 — Bootstrap a fresh AWS EC2 g4dn instance for the pipeline.
#
# If you launched the instance with the AWS Deep Learning AMI, the NVIDIA
# driver, Docker and the NVIDIA Container Toolkit are ALREADY installed and you
# can skip straight to the verification block at the bottom.
#
# This script fills the gaps on a plain Ubuntu 22.04 AMI.
#
# COST REMINDER: this runs on a paid GPU instance (Phase B). Use a Spot
# instance, do all GPU work in one session, then TERMINATE the instance.
#
set -euo pipefail

echo "==> [1/4] Installing base packages (ffmpeg, unzip, curl) ..."
sudo apt-get update -y
sudo apt-get install -y ffmpeg unzip curl ca-certificates

if ! command -v docker >/dev/null 2>&1; then
  echo "==> [2/4] Installing Docker ..."
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker "${USER}"
else
  echo "==> [2/4] Docker already installed — skipping."
fi

if ! docker info 2>/dev/null | grep -qi nvidia; then
  echo "==> [3/4] Installing NVIDIA Container Toolkit ..."
  curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
    | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
  curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
    | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
    | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
  sudo apt-get update -y
  sudo apt-get install -y nvidia-container-toolkit
  sudo nvidia-ctk runtime configure --runtime=docker
  sudo systemctl restart docker
else
  echo "==> [3/4] NVIDIA Container Toolkit already configured — skipping."
fi

echo "==> [4/4] Verifying the GPU is visible ..."
nvidia-smi -L
echo "==> Verifying Docker can reach the GPU ..."
sudo docker run --rm --gpus all nvcr.io/nvidia/cuda:12.3.2-base-ubuntu22.04 nvidia-smi -L

cat <<'EOF'

==> EC2 setup complete.

Next steps (all in this single GPU session to minimize cost):
  1. ngc config set                      # paste your NGC API key
  2. bash models/download_peoplenet.sh   # download PeopleNet
  3. bash scripts/convert_tensorrt.sh    # build the TensorRT engine
  4. bash data/download_dataset.sh && bash data/build_video.sh
  5. bash scripts/run_local.sh           # run the pipeline -> output/result.mp4
  6. (optional) bash scripts/run_triton.sh
  7. Copy output/ off the instance, then TERMINATE the instance.

EOF
