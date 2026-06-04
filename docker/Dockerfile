# =============================================================================
# Step 6 — Containerize the DeepStream person-detection pipeline.
#
# Base image is NVIDIA's official DeepStream 6.4 container (free, from NGC). It
# already contains DeepStream, GStreamer, CUDA, TensorRT and the deepstream-app
# reference application — so this Dockerfile only adds our project files.
#
# Build (from the project root):
#   docker build -f docker/Dockerfile -t deepstream-person-ai .
#
# Run (embedded-inference mode):
#   docker run --gpus all --rm \
#     -v "$(pwd)/output:/opt/capstone/output" \
#     deepstream-person-ai
# =============================================================================

FROM nvcr.io/nvidia/deepstream:6.4-triton-multiarch

# Project lives under /opt/capstone inside the container.
WORKDIR /opt/capstone

# Copy the pipeline assets. (data/raw and output are excluded via .dockerignore.)
COPY configs/  /opt/capstone/configs/
COPY models/   /opt/capstone/models/
COPY data/     /opt/capstone/data/
COPY scripts/  /opt/capstone/scripts/

# Output directory — bind-mounted at run time so results land on the host.
RUN mkdir -p /opt/capstone/output

# deepstream-app resolves relative config-file= paths against the working dir,
# so run from the configs directory.
WORKDIR /opt/capstone/configs

# Default: run the embedded-inference (nvinfer) pipeline.
CMD ["deepstream-app", "-c", "deepstream_app_config.txt"]
