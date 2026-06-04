#!/usr/bin/env python3
"""
Optional Step 9 enhancement — structured per-frame analytics log.

This script is an ALTERNATIVE runner to `deepstream-app`. It builds the same
DeepStream pipeline in Python (so we can attach a probe), runs PeopleNet +
nvtracker + nvdsanalytics on `data/input.mp4`, writes the annotated video to
`output/result.mp4`, and ALSO writes a structured JSON-Lines event log to
`output/events.log` with one record per frame:

    {
      "frame": 123,
      "pts_ns": 4100000000,
      "stream_id": 0,
      "people_total": 7,
      "people_in_zone": 2,
      "overcrowding": false,
      "in_zone_ids": [3, 11]
    }

Requirements (already present in the nvcr.io/nvidia/deepstream:6.4-triton image):
    * python3, gi (GObject Introspection), GStreamer-1.0
    * `pyds` (DeepStream Python bindings, installed in the container at
      /opt/nvidia/deepstream/deepstream/lib/pyds.so)

Run (inside the DeepStream container; Phase B, GPU required):

    python3 scripts/analytics_logger.py

Notes:
  * `deepstream-app` (via `scripts/run_local.sh`) is still the SIMPLE default —
    this script is provided so Step 9 can produce a machine-readable event log
    without standing up Kafka/MQTT.
  * Pipeline mirrors `configs/deepstream_app_config.txt`; the nvinfer config
    file is loaded directly so detection settings stay in one place.
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

import gi
gi.require_version("Gst", "1.0")
from gi.repository import GLib, Gst  # noqa: E402

try:
    import pyds  # type: ignore
except ImportError:
    sys.stderr.write(
        "ERROR: pyds not found. Run this script INSIDE the DeepStream container "
        "(nvcr.io/nvidia/deepstream:6.4-triton-multiarch).\n"
    )
    sys.exit(1)


# ---- Paths (container layout) -----------------------------------------------
PROJECT = Path("/opt/capstone")
INPUT = PROJECT / "data" / "input.mp4"
OUTPUT_DIR = PROJECT / "output"
OUTPUT_VIDEO = OUTPUT_DIR / "result.mp4"
EVENTS_LOG = OUTPUT_DIR / "events.log"

INFER_CFG = PROJECT / "configs" / "config_infer_peoplenet.txt"
TRACKER_CFG = PROJECT / "configs" / "config_tracker.yml"
ANALYTICS_CFG = PROJECT / "configs" / "config_nvdsanalytics.txt"
TRACKER_LIB = "/opt/nvidia/deepstream/deepstream/lib/libnvds_nvmultiobjecttracker.so"

MUXER_W, MUXER_H = 1920, 1080


# ---- Probe ------------------------------------------------------------------
def osd_sink_pad_buffer_probe(pad, info, log_fh):
    """
    Probe attached to the nvdsosd sink pad. For each buffer (= a batch of frames,
    here batch=1), walk the metadata, count total people and people inside the
    restricted ROI, and append a JSON line to events.log.
    """
    buf = info.get_buffer()
    if buf is None:
        return Gst.PadProbeReturn.OK

    batch_meta = pyds.gst_buffer_get_nvds_batch_meta(hash(buf))
    if batch_meta is None:
        return Gst.PadProbeReturn.OK

    l_frame = batch_meta.frame_meta_list
    while l_frame is not None:
        try:
            frame_meta = pyds.NvDsFrameMeta.cast(l_frame.data)
        except StopIteration:
            break

        total = 0
        in_zone_ids = []

        l_obj = frame_meta.obj_meta_list
        while l_obj is not None:
            try:
                obj_meta = pyds.NvDsObjectMeta.cast(l_obj.data)
            except StopIteration:
                break
            total += 1

            # Walk user-meta on this object to find nvdsanalytics ROI hits.
            l_user = obj_meta.obj_user_meta_list
            while l_user is not None:
                try:
                    user_meta = pyds.NvDsUserMeta.cast(l_user.data)
                except StopIteration:
                    break
                if user_meta.base_meta.meta_type == pyds.nvds_get_user_meta_type(
                    "NVIDIA.DSANALYTICSOBJ.USER_META"
                ):
                    a_meta = pyds.NvDsAnalyticsObjInfo.cast(user_meta.user_meta_data)
                    if a_meta.roiStatus and "RZ" in a_meta.roiStatus:
                        in_zone_ids.append(int(obj_meta.object_id))
                try:
                    l_user = l_user.next
                except StopIteration:
                    break
            try:
                l_obj = l_obj.next
            except StopIteration:
                break

        # Frame-level analytics (overcrowding flag).
        overcrowding = False
        l_user = frame_meta.frame_user_meta_list
        while l_user is not None:
            try:
                user_meta = pyds.NvDsUserMeta.cast(l_user.data)
            except StopIteration:
                break
            if user_meta.base_meta.meta_type == pyds.nvds_get_user_meta_type(
                "NVIDIA.DSANALYTICSFRAME.USER_META"
            ):
                a_meta = pyds.NvDsAnalyticsFrameMeta.cast(user_meta.user_meta_data)
                if a_meta.ocStatus:
                    overcrowding = True
            try:
                l_user = l_user.next
            except StopIteration:
                break

        record = {
            "frame": int(frame_meta.frame_num),
            "pts_ns": int(frame_meta.buf_pts),
            "stream_id": int(frame_meta.source_id),
            "people_total": total,
            "people_in_zone": len(in_zone_ids),
            "overcrowding": overcrowding,
            "in_zone_ids": in_zone_ids,
        }
        log_fh.write(json.dumps(record) + "\n")
        log_fh.flush()

        try:
            l_frame = l_frame.next
        except StopIteration:
            break

    return Gst.PadProbeReturn.OK


# ---- Pipeline ---------------------------------------------------------------
def make_element(kind: str, name: str):
    el = Gst.ElementFactory.make(kind, name)
    if not el:
        raise RuntimeError(f"failed to create element: {kind}")
    return el


def build_pipeline(input_path: Path, output_path: Path) -> tuple[Gst.Pipeline, Gst.Element]:
    Gst.init(None)
    pipeline = Gst.Pipeline()

    src = make_element("filesrc", "src")
    src.set_property("location", str(input_path))
    demux = make_element("qtdemux", "demux")
    h264parse_in = make_element("h264parse", "h264parse_in")
    decoder = make_element("nvv4l2decoder", "decoder")

    muxer = make_element("nvstreammux", "muxer")
    muxer.set_property("width", MUXER_W)
    muxer.set_property("height", MUXER_H)
    muxer.set_property("batch-size", 1)
    muxer.set_property("batched-push-timeout", 40000)
    muxer.set_property("live-source", 0)

    pgie = make_element("nvinfer", "pgie")
    pgie.set_property("config-file-path", str(INFER_CFG))

    tracker = make_element("nvtracker", "tracker")
    tracker.set_property("tracker-width", 640)
    tracker.set_property("tracker-height", 384)
    tracker.set_property("ll-lib-file", TRACKER_LIB)
    tracker.set_property("ll-config-file", str(TRACKER_CFG))

    analytics = make_element("nvdsanalytics", "analytics")
    analytics.set_property("config-file", str(ANALYTICS_CFG))

    convert1 = make_element("nvvideoconvert", "convert1")
    osd = make_element("nvdsosd", "osd")

    convert2 = make_element("nvvideoconvert", "convert2")
    encoder = make_element("nvv4l2h264enc", "encoder")
    encoder.set_property("bitrate", 4000000)
    h264parse_out = make_element("h264parse", "h264parse_out")
    mp4mux = make_element("qtmux", "mp4mux")
    sink = make_element("filesink", "sink")
    sink.set_property("location", str(output_path))
    sink.set_property("sync", 0)

    for el in (src, demux, h264parse_in, decoder, muxer, pgie, tracker, analytics,
               convert1, osd, convert2, encoder, h264parse_out, mp4mux, sink):
        pipeline.add(el)

    # filesrc -> qtdemux (dynamic pad) -> h264parse -> nvv4l2decoder -> muxer.sink_0
    src.link(demux)

    def on_demux_pad(_demux, pad):
        caps = pad.get_current_caps()
        if caps and "video" in caps.to_string():
            pad.link(h264parse_in.get_static_pad("sink"))

    demux.connect("pad-added", on_demux_pad)
    h264parse_in.link(decoder)

    sinkpad = muxer.request_pad_simple("sink_0")
    srcpad = decoder.get_static_pad("src")
    if not sinkpad or not srcpad:
        raise RuntimeError("muxer/decoder pad linking failed")
    srcpad.link(sinkpad)

    # muxer -> pgie -> tracker -> analytics -> convert1 -> osd -> convert2 ->
    #   encoder -> h264parse_out -> qtmux -> filesink
    muxer.link(pgie)
    pgie.link(tracker)
    tracker.link(analytics)
    analytics.link(convert1)
    convert1.link(osd)
    osd.link(convert2)
    convert2.link(encoder)
    encoder.link(h264parse_out)
    h264parse_out.link(mp4mux)
    mp4mux.link(sink)

    return pipeline, osd


def main() -> int:
    if not INPUT.exists():
        print(f"ERROR: missing input video at {INPUT}. Run data/build_video.sh first.")
        return 2
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    pipeline, osd = build_pipeline(INPUT, OUTPUT_VIDEO)

    log_fh = open(EVENTS_LOG, "w")
    osd_sink = osd.get_static_pad("sink")
    osd_sink.add_probe(Gst.PadProbeType.BUFFER, osd_sink_pad_buffer_probe, log_fh)

    loop = GLib.MainLoop()

    def on_bus_message(_bus, msg):
        t = msg.type
        if t == Gst.MessageType.EOS:
            print("end-of-stream")
            loop.quit()
        elif t == Gst.MessageType.ERROR:
            err, dbg = msg.parse_error()
            print(f"ERROR: {err} ({dbg})")
            loop.quit()

    bus = pipeline.get_bus()
    bus.add_signal_watch()
    bus.connect("message", on_bus_message)

    pipeline.set_state(Gst.State.PLAYING)
    try:
        loop.run()
    finally:
        pipeline.set_state(Gst.State.NULL)
        log_fh.close()
        print(f"Wrote {OUTPUT_VIDEO}")
        print(f"Wrote {EVENTS_LOG}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
