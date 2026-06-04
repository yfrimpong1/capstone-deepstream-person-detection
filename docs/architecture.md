# Architecture

## Pipeline overview

![DeepStream pipeline](architecture.png)

A vector (SVG) version is also available: [`architecture.svg`](architecture.svg).

### ASCII reference

```
                          AWS EC2 g4dn.xlarge (NVIDIA T4, Spot)
  ┌──────────────────────────────────────────────────────────────────────────┐
  │  Docker container: deepstream-person-ai  (base: deepstream:6.4-triton)     │
  │                                                                            │
  │  data/input.mp4                                                            │
  │       │                                                                    │
  │       ▼                                                                    │
  │  ┌─────────┐   ┌───────────┐   ┌──────────┐   ┌───────────┐                │
  │  │ uridec- │──▶│ nvstream- │──▶│ nvinfer  │──▶│ nvtracker │──▶ ...          │
  │  │ odebin  │   │  mux      │   │ PeopleNet│   │  NvDCF    │                 │
  │  │ (source)│   │ (batch)   │   │ (TensorRT│   │ (IDs)     │                 │
  │  └─────────┘   └───────────┘   │  engine) │   └───────────┘                 │
  │                                └──────────┘         │                      │
  │                                                     ▼                      │
  │   ┌──────────┐   ┌──────────┐   ┌──────────────────────┐                   │
  │   │  mp4     │◀──│ nvdsosd  │◀──│ nvdsanalytics         │                   │
  │   │  sink    │   │ (draw)   │   │ (restricted-zone ROI, │                   │
  │   └────┬─────┘   └──────────┘   │  overcrowding alert)  │                   │
  │        │                        └──────────────────────┘                   │
  └────────┼───────────────────────────────────────────────────────────────────┘
           ▼
   output/result.mp4   +   output/run_local.log
```

## Stage-by-stage

| Stage | Plugin | Role |
|-------|--------|------|
| Source | `uridecodebin` | Reads and hardware-decodes `data/input.mp4`. |
| Batching | `nvstreammux` | Forms a batched buffer for inference. |
| Detection | `nvinfer` | Runs the PeopleNet TensorRT engine; emits person boxes. |
| Tracking | `nvtracker` (NvDCF) | Assigns a stable ID to each person across frames. |
| Analytics | `nvdsanalytics` | Flags people inside the restricted polygon; overcrowding alert. |
| Display | `nvdsosd` | Draws boxes, IDs, the ROI polygon, and counts. |
| Sink | encoded file sink | Writes `output/result.mp4`. |

## Two inference modes

- **Embedded (default):** `nvinfer` runs the TensorRT engine in-process.
  Single container — `deepstream_app_config.txt`. Simplest, lowest latency.
- **Triton (Step 7 variant):** `nvinferserver` forwards frames over gRPC to a
  separate Triton Inference Server container — `deepstream_app_config_triton.txt`
  + `docker-compose.yml`. Demonstrates decoupled, independently scalable inference.

## Why these components

The full rationale for every product and service — DeepStream, TensorRT, Triton,
PeopleNet, NGC, the AWS instance, etc. — is documented in
[`../TECH_STACK_RATIONALE.md`](../TECH_STACK_RATIONALE.md).

## Cloud deployment

The pipeline runs on an AWS EC2 `g4dn.xlarge` **Spot** instance (NVIDIA T4). All
authoring is done with no GPU (Phase A); the instance is started only for TensorRT
conversion and the demo run (Phase B), then terminated. See
[`../README.md`](../README.md) for the exact provisioning steps.
