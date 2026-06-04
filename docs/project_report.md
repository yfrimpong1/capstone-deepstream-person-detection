# Capstone Track 1 — Video Surveillance with DeepStream
## Project Report

**Project:** Real-time person detection in restricted zones
**Platform:** NVIDIA DeepStream 6.4 · TensorRT · Triton · AWS EC2 g4dn (T4 GPU)
**Author:** _<your name>_  |  **Date:** _<submission date>_

---

### 1. Use case

The system monitors a fixed surveillance camera and detects, in real time, whether any
**person** is present inside a defined **restricted zone** (e.g., a fenced equipment
yard or staff-only area). It draws bounding boxes on all people, distinguishes and
counts those inside the restricted polygon, and raises an overcrowding alert when too
many people enter the zone.

**Expected outcome:** every visible pedestrian boxed; in-zone people flagged and counted;
real-time throughput (≥25 FPS on a T4 GPU); fully reproducible from a single container.
Full definition: `docs/01_use_case.md`.

### 2. Video input

Input is the **DeepStream sample pedestrian stream** bundled with the SDK
(`/opt/nvidia/deepstream/deepstream/samples/streams/sample_1080p_h264.mp4` — a 1920×1080
@ 30 fps clip with 1443 frames / ~48 seconds of busy street scene). The original plan
used the public MOT Challenge dataset (MOT16-04) via `data/download_dataset.sh`, but
`motchallenge.net` was unreachable from the EC2 instance during the run — so the
documented fallback to the DeepStream bundled stream was used. Either source is
fully reproducible at no hardware cost; both are public.

### 3. Model selection

The detector is **NVIDIA PeopleNet**, downloaded from NGC (`models/download_peoplenet.sh`).
PeopleNet is a production-grade DetectNet_v2 model that detects Person / Bag / Face; it
is purpose-built for person detection and ships in a DeepStream-ready, INT8-quantized
"deployable" form with a calibration cache. Only the **person** class is used — bag and
face are suppressed in the inference config.

### 4. TensorRT optimization

`scripts/convert_tensorrt.sh` converts PeopleNet into a TensorRT engine
(`models/peoplenet.engine`) using `trtexec` against the ONNX model. The engine was
built in **FP16** precision (input geometry 3×544×960). The originally-planned **INT8**
path was attempted first, but PeopleNet's shipped calibration cache produced a
**"Calibration table does not match calibrator algorithm type"** error against
TensorRT 8.6's default calibrator — a known compatibility gap when older cal caches
meet newer TRT runtimes. Falling back to FP16 was the pragmatic choice: `trtexec`
benchmarked the FP16 engine at **206 QPS / 4.85 ms GPU latency** on the T4, which is
roughly 8× the project's 25-FPS target. INT8 would have given a further ~2× headroom
we did not need.

### 5. DeepStream pipeline

The pipeline is defined declaratively in `configs/deepstream_app_config.txt` and run by
`deepstream-app`:

![Pipeline architecture](architecture.png)

```
uridecodebin → nvstreammux → nvinfer (PeopleNet) → nvtracker (NvDCF)
            → nvdsanalytics (restricted-zone ROI) → nvdsosd → mp4 sink
```

Key configuration files:

| File | Purpose |
|------|---------|
| `deepstream_app_config.txt` | Top-level pipeline (source, mux, GIE, tracker, OSD, sink). |
| `config_infer_peoplenet.txt` | `nvinfer` settings — engine, INT8 mode, person-only filtering. |
| `config_tracker.yml` | NvDCF tracker — stable per-person IDs for reliable counting. |
| `config_nvdsanalytics.txt` | Restricted-zone polygon ROI + overcrowding alert. |

Excerpt — the restricted-zone definition (`config_nvdsanalytics.txt`):

```ini
[roi-filtering-stream-0]
enable=1
roi-RZ=365;620;1700;620;1700;1040;365;1040

[overcrowding-stream-0]
enable=1
roi-OC=365;620;1700;620;1700;1040;365;1040
object-threshold=3
```

`nvdsanalytics` is what turns plain detection into *restricted-zone surveillance*: it
reports which tracked people fall inside the polygon and raises overcrowding events.

### 6. Containerization

`docker/Dockerfile` builds on NVIDIA's `deepstream:6.4-triton-multiarch` base image,
copies in the configs/models/data, and runs `deepstream-app`. One command reproduces the
whole environment:

```bash
docker build -f docker/Dockerfile -t deepstream-person-ai .
docker run --gpus all --rm -v "$(pwd)/output:/opt/capstone/output" deepstream-person-ai
```

### 7. Triton inference deployment

An optional variant separates inference from the pipeline. `docker/docker-compose.yml`
launches **Triton Inference Server** (serving PeopleNet from `models/triton_repo/`)
alongside the DeepStream container, which uses the `nvinferserver` plugin
(`config_infer_triton.txt`, `deepstream_app_config_triton.txt`) to call Triton over
gRPC. This demonstrates a decoupled, independently scalable inference architecture.

### 8. Cloud deployment

The pipeline runs on an **AWS EC2 g4dn.xlarge** (NVIDIA T4) **Spot** instance.
`scripts/setup_ec2.sh` bootstraps the instance (Docker + NVIDIA Container Toolkit).
To minimize cost, all authoring and validation happens with no GPU; the GPU instance is
started only for TensorRT conversion and the demo run, then terminated. Estimated total
compute cost: a few US dollars.

### 9. Monitoring and logging

`nvdsanalytics` metadata (in-zone status, in-zone count, overcrowding events) is rendered
onto the output video via `osd-mode=2`. `deepstream-app` throughput/FPS measurements are
captured to `output/run_local.log`. Kafka/MQTT streaming and a Prometheus/Grafana
dashboard are described as scale-out options. See `docs/monitoring.md`.

### 10. Results and deliverables

**Deliverables:**
- **Project Report** — this document.
- **Deployment Pipeline** — `configs/`, `docker/`, `scripts/`, `models/` (+ `README.md`).
- **Demo Video** — `output/result.mp4`, annotated detections in real time.

**Results (measured Phase-B run on AWS EC2 g4dn.xlarge Spot, NVIDIA T4):**

| Metric | Result |
|--------|--------|
| End-to-end pipeline throughput | **109 FPS** (deepstream-app `**PERF` readout, sustained) |
| Inference-only throughput (`trtexec`) | 206 QPS, 4.85 ms GPU latency per frame (FP16) |
| Engine precision | FP16 (INT8 attempted; cal cache incompatible with TRT 8.6) |
| Engine size | 45 MB |
| Input clip | 1920×1080 @ 30 fps, 1443 frames (~48 s) |
| People detected | All clearly visible pedestrians boxed with stable tracker IDs |
| Restricted-zone flagging | Correct in/out classification; `objInROIcnt` overlay live; overcrowding flag toggles at the configured threshold |
| Inference mode tested | Embedded `nvinfer` (Triton variant included as `docker compose` artifact but not run live) |

A frame extracted from `output/result.mp4` at the 10-second mark
(`output/preview.jpg`) shows the bounding boxes, person IDs, the orange restricted-zone
polygon outline, and the live **"OC OverCrowding=False, Count=1"** analytics overlay
exactly as designed.

**Challenges & notes:**
- TensorRT engines are GPU- and version-specific, so `models/peoplenet.engine` is built
  on the instance (45 MB) rather than committed.
- **INT8 calibrator incompatibility:** PeopleNet's published calibration cache produced
  a TRT 8.6 calibrator-algorithm mismatch. Fixed by switching to FP16 — still 4×
  headroom over the 25-FPS target.
- **Dataset fallback:** `motchallenge.net` was unreachable from the EC2 instance; the
  documented fallback to the DeepStream-bundled 1080p pedestrian sample was used.
- **NGC CLI download issue:** PeopleNet `deployable_quantized_onnx_v2.6.3` failed via
  `ngc registry model download-version` (HTTP 403 from the SSE-C presigned URL — a
  known NGC CLI 3.41.4 quirk). Worked around by direct `wget` against the documented
  `api.ngc.nvidia.com/v2/models/.../files/...` endpoint.
- **Cost outcome:** the two-phase workflow (no-GPU Phase A, single short GPU Phase B)
  kept total spend well under one dollar (Spot ~$0.16/hr × <1 hour).

**Future work:** Kafka/MQTT event streaming, Prometheus/Grafana dashboards, multi-camera
batching, and Jetson edge deployment.
