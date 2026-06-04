# Technology Stack Rationale — Planning Document

> **Status:** Internal planning / reference document.
> **This file is NOT one of the graded deliverables.** The graded deliverables are the
> Project Report (`docs/project_report.md`), the Deployment Pipeline (`configs/`,
> `docker/`, `scripts/`, `models/`), and the Demo Video. This document exists solely to
> record *what* every product, service, and solution in the project is and *why* it was
> chosen, so the reasoning is captured in one place.

## Purpose

Capstone Track 1 asks for a real-time video surveillance pipeline built on NVIDIA
DeepStream. There are many ways to assemble such a pipeline; this document explains the
specific choices made for **person detection in restricted zones**, running on a **cloud
GPU VM**, using a **public dataset**, with a hard constraint of **minimum cost**.

Two principles drive every choice below:

1. **Free / open-source first.** Every piece of software in the stack is free to use.
   The only thing that costs money is GPU compute time.
2. **Pay for GPU only when strictly necessary.** All authoring and static validation
   happens with no GPU (Phase A). A GPU instance is started only for TensorRT engine
   conversion and the final demo run (Phase B), then terminated immediately.

---

## 1. NVIDIA DeepStream SDK

**What it is.** DeepStream is NVIDIA's SDK for building GPU-accelerated streaming video
analytics pipelines. It is a set of plugins built on top of the GStreamer multimedia
framework that handle hardware-accelerated video decode, batching of multiple streams,
neural-network inference, object tracking, on-screen display, and output.

**Why we use it.** The assignment explicitly mandates DeepStream — it is the subject of
the capstone. Beyond that, it is the right tool: it provides drop-in plugins
(`nvinfer`, `nvtracker`, `nvdsanalytics`, `nvdsosd`) so the whole detect → track →
analyze → annotate pipeline is expressed as a configuration file rather than custom C++
or Python. The `deepstream-app` reference application can run an entire pipeline from a
single `.txt` config.

**Cost.** Free. DeepStream is distributed under NVIDIA's free software license and the
container image is pulled from NGC at no charge.

## 2. GStreamer

**What it is.** An open-source, cross-platform multimedia framework for building media
pipelines from modular elements (sources, decoders, filters, sinks).

**Why we use it.** DeepStream *is* a collection of GStreamer plugins — using DeepStream
means using GStreamer underneath. We rely on its standard elements for reading the input
video file, decoding it, and writing the annotated output file.

**Cost.** Free, open source (LGPL).

## 3. NVIDIA TensorRT

**What it is.** TensorRT is NVIDIA's deep-learning inference optimizer and runtime. It
takes a trained model and produces a hardware-specific "engine" that runs inference with
much lower latency and memory use, applying optimizations such as layer fusion,
precision calibration (FP16/INT8), and kernel auto-tuning.

**Why we use it.** Step 4 of the assignment explicitly requires converting the model to
a TensorRT engine to "reduce inference latency and size." On the T4 GPU, a
TensorRT-optimized PeopleNet engine is the difference between a sluggish demo and
comfortable real-time (≥25 FPS) throughput.

**Precision used.** **FP16.** The original plan was INT8 (using PeopleNet's shipped
calibration cache), but TensorRT 8.6's default calibrator could not consume that cache
("Calibration table does not match calibrator algorithm type") — a known compatibility
gap between older TLT-era cal caches and newer TRT runtimes. We fell back to FP16,
which `trtexec` benchmarks at 206 QPS / 4.85 ms on the T4 — about 8× the 25-FPS target,
so INT8's further ~2× headroom was unnecessary.

**Cost.** Free. TensorRT ships inside the DeepStream container.

## 4. NVIDIA Triton Inference Server

**What it is.** Triton is an open-source model-serving system. It loads one or more
models from a "model repository" and exposes them over HTTP and gRPC, handling batching,
concurrency, and multiple framework backends (TensorRT, ONNX, PyTorch, etc.).

**Why we use it.** Step 7 of the assignment offers Triton as an architecture variant
that *separates* inference from the rest of the pipeline. Including it demonstrates a
client/server inference architecture: DeepStream becomes a Triton client (via the
`nvinferserver` plugin) instead of running the model in-process. This strengthens the
project report and shows the scalable deployment pattern. It is kept as an optional
"advanced mode"; the simpler embedded-inference mode remains the default.

**Cost.** Free and genuinely open source — Triton is Apache-2.0 licensed.

## 5. PeopleNet (model, from NGC)

**What it is.** PeopleNet is a pretrained object-detection model published by NVIDIA on
NGC. It detects three classes — Person, Bag, and Face — and was trained on a large
proprietary dataset of people in real-world camera scenes. A pruned, INT8-quantized
"deployable" variant is provided specifically for DeepStream.

**Why we use it.** Our use case is person detection. PeopleNet is purpose-built for
exactly that, ships in a DeepStream-ready form, and comes with an INT8 calibration file
— so there is no training and minimal conversion glue compared to adapting a generic
detector like YOLO. It is accurate on surveillance-style footage out of the box.

**Cost.** Free to download and use from NGC.

## 6. NGC (NVIDIA GPU Cloud) Registry

**What it is.** NGC is NVIDIA's hosted catalog of GPU-optimized software — container
images (DeepStream, Triton) and pretrained models (PeopleNet).

**Why we use it.** It is the official, authoritative source for the DeepStream and
Triton container images and for the PeopleNet model. Pulling from NGC guarantees
versions that are tested to work together.

**Cost.** Free. Requires a free NGC account and an API key (the key is needed for the
`ngc` CLI to download models). The README documents this prerequisite.

## 7. tao-converter / trtexec (model → TensorRT engine)

**What it is.** Two tools that turn a model into a TensorRT engine. `tao-converter` is
the NVIDIA TAO toolkit converter that consumes encrypted `.etlt` models (and is the
current replacement for the deprecated `tlt-converter` named in the assignment PDF).
`trtexec` is the general-purpose TensorRT command-line tool that builds engines from
ONNX files and benchmarks them.

**Why we use it.** Step 4 needs a concrete way to produce `peoplenet.engine`. Depending
on which PeopleNet artifact format we obtain (`.etlt` vs `.onnx`), one of these tools
builds the INT8 engine using PeopleNet's calibration file.

**Cost.** Free. Both ship with the DeepStream / TensorRT tooling.

## 8. nvdsanalytics plugin

**What it is.** A DeepStream plugin that runs analytics rules on detected and tracked
objects — region-of-interest (ROI) filtering, line-crossing counts, direction
detection, and overcrowding alerts.

**Why we use it.** This plugin is what turns plain object detection into *restricted-zone
surveillance*. We define a polygon ROI representing the restricted area; nvdsanalytics
reports which detected people fall inside it and raises overcrowding events. Without it,
the pipeline would only draw boxes; with it, the pipeline answers the actual use-case
question: "is someone in the restricted zone?"

**Cost.** Free; part of DeepStream.

## 9. nvtracker (NvDCF tracker)

**What it is.** The DeepStream tracking plugin. NvDCF is one of its built-in trackers — a
discriminative correlation-filter tracker that assigns and maintains a consistent ID for
each object across frames.

**Why we use it.** Detection alone gives boxes per frame but no notion of *the same
person over time*. The tracker provides stable IDs, which makes counting reliable
(a person is not counted repeatedly) and makes ROI dwell-time logic possible.

**Cost.** Free; part of DeepStream.

## 10. MOT Challenge dataset

**What it is.** The Multiple Object Tracking (MOT) Challenge is a public benchmark
dataset of video sequences focused on pedestrians, distributed as numbered image frames
with annotations.

**Why we use it.** The use case is person detection, and MOT sequences are dense with
pedestrians in realistic surveillance-style camera angles. It is publicly available and
license-clear, so it is reproducible by a grader and incurs no cost — unlike a real
camera, which would require hardware.

**Cost.** Free to download.

## 11. ffmpeg

**What it is.** The standard open-source command-line tool for converting and processing
audio/video.

**Why we use it.** MOT Challenge sequences are delivered as individual JPEG frames.
DeepStream's file source expects a video file, so `ffmpeg` assembles the frame sequence
into a single `.mp4` at the sequence's native frame rate.

**Cost.** Free, open source.

## 12. Docker

**What it is.** The standard container engine — packages an application together with
all its dependencies into a portable image.

**Why we use it.** Step 6 requires containerizing the pipeline. A container makes the
project reproducible: a grader runs one `docker run` command and gets the exact same
environment, with no manual installation of DeepStream, GStreamer, or CUDA libraries.

**Cost.** Free (Docker Engine / Docker CE is open source).

## 13. NVIDIA Container Toolkit

**What it is.** A piece of software that lets Docker containers access the host's NVIDIA
GPU (this is what makes `docker run --gpus all` work).

**Why we use it.** The DeepStream container needs the GPU. Without the toolkit, the
container would run on CPU only — or fail. It is the bridge between Docker and the GPU.

**Cost.** Free, open source.

## 14. AWS EC2 g4dn.xlarge — Spot instance

**What it is.** An Amazon EC2 virtual machine type with one NVIDIA T4 GPU. A *Spot*
instance uses AWS's spare capacity at a steep discount in exchange for the (rare, for
short jobs) possibility of interruption.

**Why we use it.** The project needs a GPU and the user chose a cloud VM rather than
edge hardware. g4dn.xlarge is the assignment's first suggestion and is widely documented.
We use the **Spot** pricing model specifically to minimize cost: Spot runs roughly
70% cheaper than on-demand (~$0.16/hr vs ~$0.53/hr). Because all GPU work is batched into
one short session (Phase B), interruption risk is negligible and total spend stays to a
few dollars.

**Cost.** This is the **only paid component in the entire project.** Mitigated by: Spot
pricing, batching all GPU work into one session, and **terminating** the instance
immediately afterward.

## 15. AWS Deep Learning AMI

**What it is.** A prebuilt Amazon Machine Image (the VM's disk template) that already
contains the NVIDIA driver, Docker, and the NVIDIA Container Toolkit.

**Why we use it.** Starting from this image skips a long manual driver/Docker install.
Less setup time means fewer GPU-billed minutes — it directly serves the cost goal.

**Cost.** Free (no surcharge over the underlying EC2 instance price).

## 16. Kafka / MQTT and Prometheus / Grafana (optional monitoring)

**What they are.** Kafka and MQTT are open-source messaging systems for streaming events
to other systems. Prometheus is an open-source metrics database and Grafana an
open-source dashboard tool.

**Why we mention them.** Step 9 (monitoring) lists these as options. For this build we
implement lightweight **file-based** event logging (person count / in-ROI count per
frame), which meets the requirement at zero cost and zero extra infrastructure. The
message-broker and dashboard path is *described* in the project report as a future
scale-out option but is not built, to keep the project simple and free.

**Cost.** All free / open source — but not deployed, to avoid added complexity.

---

## Cost summary

| Category | Cost |
|----------|------|
| All software (DeepStream, Triton, TensorRT, GStreamer, Docker, ffmpeg, toolkit) | Free |
| PeopleNet model + NGC account | Free |
| MOT Challenge dataset | Free |
| AWS EC2 g4dn.xlarge GPU compute | **Only paid item** — minimized via Spot pricing + single short Phase-B session + immediate termination |
| **Estimated total project cost** | **A few US dollars** |

## Phasing recap (how cost is controlled)

- **Phase A — no GPU, free:** author and statically validate all configs, scripts,
  Dockerfiles, and documentation. No cloud instance running.
- **Phase B — GPU on, paid:** in a single focused session, provision the Spot instance,
  build the TensorRT engine, build and run the container, test the Triton path, capture
  the demo output, then **terminate** the instance.
