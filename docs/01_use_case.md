# Step 1 — Use Case Definition

## Scenario

**Person detection in a restricted zone.**

A fixed, overhead-mounted camera monitors an area that contains a restricted zone — for
example, a fenced equipment yard, a machinery bay, or a "staff-only" section of a
facility. The system must continuously analyze the video feed and determine, in real
time, whether any person is present inside the restricted zone.

This scenario is chosen because it is a realistic, high-value surveillance task: it maps
directly to perimeter security, workplace-safety exclusion zones, and access-control
monitoring.

## Objective

Build an AI-powered real-time video analytics pipeline that:

1. Detects every person visible in the camera frame.
2. Tracks each person across frames with a stable identity.
3. Determines which detected people are inside a defined restricted-zone polygon
   (Region of Interest, ROI).
4. Annotates the video with bounding boxes, person IDs, the ROI outline, and an
   in-zone count.
5. Logs per-frame analytics (total people, people in zone, timestamp).

## Inputs and outputs

| | Description |
|---|---|
| **Input** | A pedestrian video derived from the public MOT Challenge dataset (`data/input.mp4`). Stands in for a live camera feed. |
| **Model** | NVIDIA PeopleNet (Person / Bag / Face detector), run as an INT8 TensorRT engine. |
| **Restricted zone** | A polygon ROI defined in `configs/config_nvdsanalytics.txt`. |
| **Output video** | `output/result.mp4` — original footage with overlaid detections, IDs, ROI polygon, and counts. |
| **Output log** | `output/events.log` — per-frame structured records of total and in-zone person counts. |

## Expected outcome

- **Functional:** Every person in the footage receives a bounding box; people inside the
  restricted polygon are visibly distinguished and counted; the running in-zone count is
  displayed on screen and recorded in the log.
- **Performance:** Real-time throughput on the target NVIDIA T4 GPU — a goal of
  **≥25 FPS** end-to-end on a single 1080p stream.
- **Operational:** The whole pipeline runs from a single container with one command, so
  it is reproducible by a grader without manual environment setup.

## Success criteria

| Criterion | Target |
|---|---|
| People detected | All clearly visible pedestrians have boxes |
| Restricted-zone logic | In-zone people correctly flagged and counted |
| Throughput | ≥25 FPS on NVIDIA T4 |
| Reproducibility | One `docker run` reproduces the result |
| Deliverables | Report, deployment pipeline, demo video all produced |

## Non-goals

- Person *re-identification* across non-overlapping cameras.
- Face recognition / identity matching (PeopleNet's Face class is not used for identity).
- Model retraining — the pretrained PeopleNet is used as-is.
- Edge / Jetson deployment — this build targets a cloud GPU VM.
