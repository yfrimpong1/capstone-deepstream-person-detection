# Step 9 — Monitoring and Logging

The pipeline exposes its analytics in three layers, all at zero extra cost.

## 1. DeepStream analytics metadata (implemented)

`nvdsanalytics` attaches metadata to every frame and object:

- `roiStatus` on each object — whether that person is inside the restricted polygon.
- `objInROIcnt` per frame — how many people are inside the restricted zone.
- An **overcrowding** event when the in-zone count exceeds `object-threshold` (3).

With `osd-mode=2` in `configs/config_nvdsanalytics.txt`, this metadata is drawn
directly onto `output/result.mp4`: the ROI polygon outline, per-object in/out status,
and the live in-zone count. The video itself is the primary monitoring surface.

## 2. File logging (implemented)

`scripts/run_local.sh` and `scripts/run_triton.sh` tee all `deepstream-app` output to
`output/run_local.log` / `output/run_triton.log`. Because
`enable-perf-measurement=1` is set in the app config, these logs contain periodic
throughput (FPS) lines — the record used to confirm the ≥25 FPS real-time target and
to populate the Results section of the project report.

## 3. Streaming + dashboards (described — future work)

For a production deployment, DeepStream's `nvmsgconv` + `nvmsgbroker` plugins can push
per-object events to a **Kafka** or **MQTT** broker, and a **Prometheus + Grafana**
stack can chart in-zone counts and FPS over time. This is documented as a scale-out
option rather than built, to keep the capstone simple and free — adding it requires
extra always-on infrastructure with no benefit to the graded deliverables.

## 4. Per-frame structured event log (optional alternative runner)

For a machine-readable per-frame log without the Kafka/Prometheus footprint, use the
included `scripts/analytics_logger.py`. It builds the same pipeline in Python, attaches
a `pyds` probe to the `nvdsosd` sink pad, and writes a JSON-Lines `output/events.log`
alongside `output/result.mp4`:

```json
{"frame": 123, "pts_ns": 4100000000, "stream_id": 0,
 "people_total": 7, "people_in_zone": 2,
 "overcrowding": false, "in_zone_ids": [3, 11]}
```

This is the standard DeepStream Python probe pattern. Run inside the DeepStream
container (Phase B) with `python3 scripts/analytics_logger.py`.
