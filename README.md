# Capstone Track 1 — Video Surveillance with DeepStream

Real-time **person detection in restricted zones** built on NVIDIA DeepStream 6.4, with
TensorRT optimization and an optional Triton inference deployment. Runs on an AWS EC2
g4dn (T4 GPU) instance.

This README is the run-book for the deployment pipeline. For the design rationale see
[`docs/architecture.md`](docs/architecture.md); for the graded write-up see
[`docs/project_report.md`](docs/project_report.md); for why each tool was chosen see
[`TECH_STACK_RATIONALE.md`](TECH_STACK_RATIONALE.md) (a planning doc, not a deliverable).

## Repository layout

```
configs/    DeepStream pipeline + inference + tracker + analytics configs
data/       dataset download + video-build scripts
models/     PeopleNet download script, labels, Triton model repository
docker/     Dockerfile + docker-compose (DeepStream + Triton)
scripts/    EC2 setup, TensorRT conversion, run scripts
docs/       use case, architecture, monitoring, project report
output/     generated demo video + logs (created at run time)
```

## Cost model

Every piece of **software** here is free/open source. The **only** paid component is GPU
compute. Work is split into two phases to minimize it:

- **Phase A — no GPU, free:** everything in `configs/`, `docker/`, `scripts/`, `docs/`
  is authored and reviewed with no instance running.
- **Phase B — GPU on, paid:** provision a **Spot** g4dn instance, do all GPU work in one
  session, then **terminate**. Estimated total: a few US dollars.

## Prerequisites

- A free [NGC account](https://ngc.nvidia.com) + API key (to download PeopleNet and the
  container images). Configure once with `ngc config set`.
- An AWS account able to launch a `g4dn.xlarge` Spot instance.

## Phase B — run it end to end

Launch a **g4dn.xlarge Spot instance** using the **AWS Deep Learning AMI** (NVIDIA
driver + Docker + container toolkit preinstalled). SSH in, clone/copy this folder, then:

```bash
# 1. Bootstrap the instance (skippable on the Deep Learning AMI)
bash scripts/setup_ec2.sh

# 2. Authenticate to NGC
ngc config set                       # paste your API key

# 3. Get the model and build the TensorRT engine
bash models/download_peoplenet.sh
bash scripts/convert_tensorrt.sh      # -> models/peoplenet.engine

# 4. Get the input video
bash data/download_dataset.sh
bash data/build_video.sh              # -> data/input.mp4

# 5. Run the pipeline (embedded inference)
bash scripts/run_local.sh             # -> output/result.mp4 + output/run_local.log

# 6. (Optional) run the Triton variant
bash scripts/run_triton.sh            # -> output/result_triton.mp4

# 7. Copy output/ off the instance, then TERMINATE the instance.
```

### Dataset fallback

If the MOT16 download is unavailable or too large, use the sample video bundled in the
DeepStream container instead — copy
`/opt/nvidia/deepstream/deepstream/samples/streams/sample_1080p_h264.mp4` to
`data/input.mp4` and skip steps 4 above.

## Two inference modes

| Mode | Command | Config | Notes |
|------|---------|--------|-------|
| Embedded (default) | `scripts/run_local.sh` | `deepstream_app_config.txt` | `nvinfer`, single container |
| Triton (Step 7) | `scripts/run_triton.sh` | `deepstream_app_config_triton.txt` | `nvinferserver` → Triton over gRPC |

## Verifying the result

- `output/result.mp4` shows bounding boxes on people, person IDs, the restricted-zone
  polygon, and the in-zone count.
- `output/run_local.log` contains `deepstream-app` FPS measurements — confirm ≥25 FPS.
- People entering the polygon are flagged; >3 in the zone triggers an overcrowding alert.

## Deliverables

1. **Project Report** — [`docs/project_report.md`](docs/project_report.md)
2. **Deployment Pipeline** — `configs/`, `docker/`, `scripts/`, `models/`, this README
3. **Demo Video** — `output/result.mp4` (optionally a screen capture of a live run)
