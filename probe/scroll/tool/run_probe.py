#!/usr/bin/env python3
"""Runs the scroll probe on the phone and reports how smooth each scenario was.

    python3 -I tool/run_probe.py --serial 192.168.1.12:36473 \\
        --apk build/probe/impeller.apk --label impeller

For every scenario the app is started fresh, the scenario is opened with taps,
a fixed set of swipes is played, and BACK makes the app write its frame times
to logcat. Raw frame times go to results/raw/<label>.json and the statistics to
results/<label>.json.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

PACKAGE = "dev.leaf.scroll_probe"
SCENARIOS = ["epub_sel", "epub_plain", "epub_long", "pdf_scan", "pdf_scan2", "pdf_text"]
FRAME_MS = 1000 / 60
# A pause this long between frames separates one swipe pattern from the next.
SEGMENT_GAP_MS = 4000
SEGMENTS = ["read", "fling", "fling_back"]


class Phone:
    def __init__(self, serial):
        adb = os.environ.get("ADB") or os.path.expanduser("~/.local/share/android-sdk/platform-tools/adb")
        self.base = [adb, "-s", serial]

    def adb(self, *args, timeout=120):
        done = subprocess.run(self.base + list(args), capture_output=True, text=True, timeout=timeout)
        return (done.stdout + done.stderr).replace("\r", "")

    def shell(self, command, timeout=120):
        return self.adb("shell", command, timeout=timeout)

    def log_lines(self):
        return self.adb("logcat", "-d", "-v", "raw", "-s", "flutter:V").splitlines()

    def wait_for(self, pattern, timeout):
        """Returns the first flutter log line matching [pattern], or None."""
        deadline = time.time() + timeout
        regex = re.compile(pattern)
        while time.time() < deadline:
            for line in self.log_lines():
                if regex.search(line):
                    return line
            time.sleep(0.5)
        return None

    def size(self):
        match = re.search(r"(\d+)x(\d+)", self.shell("wm size"))
        return int(match.group(1)), int(match.group(2))

    def usable(self):
        power = self.shell("dumpsys power")
        window = self.shell("dumpsys window")
        return "mWakefulness=Awake" in power and "isKeyguardShowing=true" not in window


def swipe_script(width, height):
    x = width // 2
    low, high = int(height * 0.76), int(height * 0.28)
    read = f"input swipe {x} {low} {x} {high} 1400"
    fling = f"input swipe {x} {low} {x} {high} 180; sleep 0.8"
    back = f"input swipe {x} {high} {x} {low} 180; sleep 0.8"
    return "; ".join(
        [
            f"for i in 1 2 3 4 5 6; do {read}; done",
            "sleep 8",
            f"for i in 1 2 3 4 5 6 7 8; do {fling}; done",
            "sleep 8",
            f"for i in 1 2 3 4; do {back}; done",
            "sleep 3",
        ]
    )


def percentile(values, share):
    if not values:
        return 0.0
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(round(share * (len(ordered) - 1))))]


def statistics(frames):
    """[frames] is a list of (vsync, build, raster, total), all in milliseconds."""
    if not frames:
        return {"frames": 0}
    build = [f[1] for f in frames]
    raster = [f[2] for f in frames]
    total = [f[3] for f in frames]
    # A frame that should have been drawn but was not shows up as a hole in the
    # vsync times. Holes over 200 ms are pauses between swipes, not stutter.
    missed = 0
    longest_hole = 0.0
    for previous, current in zip(frames, frames[1:]):
        gap = current[0] - previous[0]
        if gap < 200:
            missed += max(0, round(gap / FRAME_MS) - 1)
            longest_hole = max(longest_hole, gap)
    drawn = len(frames)
    return {
        "frames": drawn,
        "missed": missed,
        "on_time_percent": round(100 * drawn / (drawn + missed), 1),
        "longest_hole_ms": round(longest_hole, 1),
        "slow_build": sum(1 for v in build if v > FRAME_MS),
        "slow_raster": sum(1 for v in raster if v > FRAME_MS),
        "over_33ms": sum(1 for v in total if v > 2 * FRAME_MS),
        "over_50ms": sum(1 for v in total if v > 50),
        "build_ms": {"p50": round(percentile(build, 0.5), 1), "p90": round(percentile(build, 0.9), 1), "p99": round(percentile(build, 0.99), 1), "max": round(max(build), 1)},
        "raster_ms": {"p50": round(percentile(raster, 0.5), 1), "p90": round(percentile(raster, 0.9), 1), "p99": round(percentile(raster, 0.99), 1), "max": round(max(raster), 1)},
        "total_ms": {"p50": round(percentile(total, 0.5), 1), "p90": round(percentile(total, 0.9), 1), "p99": round(percentile(total, 0.99), 1), "max": round(max(total), 1)},
    }


def split_segments(frames):
    segments = [[]]
    for index, frame in enumerate(frames):
        if index and frame[0] - frames[index - 1][0] > SEGMENT_GAP_MS:
            segments.append([])
        segments[-1].append(frame)
    return segments


def run_scenario(phone, index, name, width, height):
    phone.shell(f"am force-stop {PACKAGE}")
    phone.adb("logcat", "-c")
    started = phone.shell(f"am start -W -n {PACKAGE}/.MainActivity")
    cold = re.search(r"TotalTime: (\d+)", started)
    if not phone.wait_for(r"LEAFPROBE\|HOME\|0\|", 30):
        return {"error": "the app did not reach its home screen", "start": started[-300:]}
    renderer = [line.strip() for line in phone.log_lines() if "rendering backend" in line or "opt-out" in line]
    for step in range(index):
        phone.shell(f"input tap {width * 3 // 4} {height // 2}")
        if not phone.wait_for(rf"LEAFPROBE\|HOME\|{step + 1}\|", 10):
            return {"error": f"could not select scenario {index}"}
    phone.shell(f"input tap {width // 4} {height // 2}")
    opened = time.time()
    if not phone.wait_for(rf"LEAFPROBE\|READY\|{name}", 120):
        return {"error": "the scenario never became ready"}
    ready_seconds = round(time.time() - opened, 1)
    phone.shell(swipe_script(width, height), timeout=300)
    phone.shell("input keyevent KEYCODE_BACK")
    end = phone.wait_for(rf"LEAFPROBE\|END\|{name}\|", 60)
    if not end:
        return {"error": "no frame data came back"}
    chunks = {}
    for line in phone.log_lines():
        match = re.search(rf"LEAFPROBE\|DATA\|{name}\|(\d+)\|(.*)", line)
        if match:
            chunks[int(match.group(1))] = match.group(2)
    frames = []
    for key in sorted(chunks):
        for entry in chunks[key].split(";"):
            vsync, build, raster, total = (int(v) / 1000 for v in entry.split(","))
            frames.append((vsync, build, raster, total))
    expected = int(end.rsplit("|", 1)[1])
    segments = split_segments(frames)
    result = {
        "renderer": renderer,
        "cold_start_ms": int(cold.group(1)) if cold else None,
        "ready_seconds": ready_seconds,
        "frames_expected": expected,
        "all": statistics(frames),
        "segments": {
            (SEGMENTS[i] if len(segments) == len(SEGMENTS) else f"part{i + 1}"): statistics(segment)
            for i, segment in enumerate(segments)
        },
    }
    return result, frames


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--serial", required=True)
    parser.add_argument("--apk", required=True)
    parser.add_argument("--label", required=True)
    parser.add_argument("--only", nargs="*", help="scenario names to run; all by default")
    args = parser.parse_args()

    phone = Phone(args.serial)
    if not phone.usable():
        sys.exit("The phone is asleep or locked.")
    width, height = phone.size()
    print(phone.adb("install", "-r", args.apk, timeout=600).strip().splitlines()[-1], flush=True)

    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    os.makedirs(os.path.join(here, "results", "raw"), exist_ok=True)
    summary, raw = {}, {}
    for index, name in enumerate(SCENARIOS):
        if args.only and name not in args.only:
            continue
        if not phone.usable():
            sys.exit("The phone fell asleep or was locked during the run.")
        outcome = run_scenario(phone, index, name, width, height)
        if isinstance(outcome, dict):
            summary[name] = outcome
            print(name, "FAILED:", outcome["error"], flush=True)
            continue
        summary[name], raw[name] = outcome
        stats = summary[name]["all"]
        print(
            f"{name}: {stats['frames']} frames, {stats['on_time_percent']}% on time, "
            f"slow raster {stats['slow_raster']}, slow build {stats['slow_build']}, "
            f"over 50 ms {stats['over_50ms']}, worst {stats['total_ms']['max']} ms",
            flush=True,
        )
    phone.shell(f"am force-stop {PACKAGE}")
    battery = re.search(r"temperature: (\d+)", phone.shell("dumpsys battery"))
    summary["_battery_temperature_c"] = int(battery.group(1)) / 10 if battery else None
    with open(os.path.join(here, "results", f"{args.label}.json"), "w") as f:
        json.dump(summary, f, indent=1)
    with open(os.path.join(here, "results", "raw", f"{args.label}.json"), "w") as f:
        json.dump(raw, f)


if __name__ == "__main__":
    main()
