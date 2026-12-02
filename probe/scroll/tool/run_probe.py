#!/usr/bin/env python3
"""Runs the scroll probe on the phone and reports how smooth each scenario was.

    python3 -I tool/run_probe.py --serial 192.168.1.12:36473 \\
        --apk build/probe/impeller.apk --label impeller

For every scenario the app is started fresh, the scenario is opened with taps,
four swipe patterns are played, and BACK makes the app write what it recorded
to logcat. Raw data goes to results/raw/<label>.json and the statistics to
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
SCENARIOS = ["epub_sel", "epub_long", "pdf_scan", "pdf_scan2_old", "pdf_scan2", "pdf_scan2_rough", "pdf_text"]
FRAME_MS = 1000 / 60
PATTERNS = ["read", "fling", "fling_back", "sideways"]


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


def patterns(width, height):
    """The swipes of each pattern, as one shell command per pattern."""
    x = width // 2
    low, high, middle = int(height * 0.76), int(height * 0.28), height // 2
    left, right = int(width * 0.3), int(width * 0.7)
    return {
        # Slow drags, the way a page is read.
        "read": f"for i in 1 2 3 4 5 6; do input swipe {x} {low} {x} {high} 1400; done",
        # Fast flicks forward, then back.
        "fling": f"for i in 1 2 3 4 5 6 7 8; do input swipe {x} {low} {x} {high} 180; sleep 0.8; done",
        "fling_back": f"for i in 1 2 3 4; do input swipe {x} {high} {x} {low} 180; sleep 0.8; done",
        # Diagonal and sideways drags, which must not move the page sideways.
        "sideways": (
            f"input swipe {left} {low} {right} {middle} 400; sleep 0.8; "
            f"input swipe {right} {low} {left} {middle} 400; sleep 0.8; "
            f"input swipe {left} {middle} {right} {middle} 400; sleep 0.8"
        ),
    }


def percentile(values, share):
    if not values:
        return 0.0
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(round(share * (len(ordered) - 1))))]


def spread(values):
    return {
        "p50": round(percentile(values, 0.5), 1),
        "p90": round(percentile(values, 0.9), 1),
        "p99": round(percentile(values, 0.99), 1),
        "max": round(max(values), 1) if values else 0.0,
    }


def statistics(positions, frames):
    """Smoothness of one pattern.

    [positions] holds (time, distance travelled, x) for every frame drawn and
    [frames] holds (vsync, build, raster, total); times are in milliseconds.

    A frame counts as moving when the content moved in it. Between two moving
    frames in a row every screen refresh should have brought a new frame, so a
    longer wait there is stutter the eye can see. Waits of 200 ms and more are
    the finger resting between swipes.
    """
    moving = 0
    missed = 0
    longest = 0.0
    for index in range(2, len(positions)):
        before, previous, current = positions[index - 2], positions[index - 1], positions[index]
        if current[1] <= previous[1]:
            continue
        moving += 1
        if previous[1] <= before[1]:
            continue
        gap = current[0] - previous[0]
        if gap < 200:
            missed += max(0, round(gap / FRAME_MS) - 1)
            longest = max(longest, gap)
    xs = [p[2] for p in positions]
    result = {
        "moving_frames": moving,
        "missed_refreshes": missed,
        "smooth_percent": round(100 * moving / (moving + missed), 1) if moving else None,
        "longest_wait_ms": round(longest, 1),
        "travelled_px": round(positions[-1][1] - positions[0][1]) if positions else 0,
        "sideways_px": round(max(xs) - min(xs), 1) if xs else 0.0,
    }
    if frames:
        result.update(
            {
                "frames": len(frames),
                "slow_build": sum(1 for f in frames if f[1] > FRAME_MS),
                "slow_raster": sum(1 for f in frames if f[2] > FRAME_MS),
                "build_ms": spread([f[1] for f in frames]),
                "raster_ms": spread([f[2] for f in frames]),
            }
        )
    return result


def chunks(lines, kind, name):
    found = {}
    for line in lines:
        match = re.search(rf"LEAFPROBE\|{kind}\|{name}\|(\d+)\|(.*)", line)
        if match:
            found[int(match.group(1))] = match.group(2)
    entries = []
    for key in sorted(found):
        entries.extend(tuple(int(v) for v in entry.split(",")) for entry in found[key].split(";"))
    return entries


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
    if not phone.wait_for(rf"LEAFPROBE\|READY\|{name}", 180):
        return {"error": "the scenario never became ready"}
    ready_seconds = round(time.time() - opened, 1)
    notes = [
        line.split("LEAFPROBE|", 1)[1]
        for line in phone.log_lines()
        if re.search(rf"LEAFPROBE\|(OPEN|RENDER|PDF|EPUB)\|{name}\|", line)
    ]
    commands = patterns(width, height)
    for pattern in PATTERNS:
        # A tap in the top left corner tells the app a new pattern starts.
        phone.shell(f"input tap {width // 10} {height // 10}")
        phone.shell(commands[pattern], timeout=300)
        time.sleep(3)
    phone.shell("input keyevent KEYCODE_BACK")
    end = phone.wait_for(rf"LEAFPROBE\|END\|{name}\|", 60)
    if not end:
        return {"error": "nothing came back"}
    lines = phone.log_lines()
    base = next((line for line in lines if f"LEAFPROBE|BASE|{name}|" in line), None)
    if not base:
        return {"error": "the recording is incomplete"}
    _, _, _, frame_base, position_base, marks = base.strip().split("|", 5)
    marks = [int(m) for m in marks.split(",") if m]
    # Absolute times in milliseconds, so frames and positions line up.
    frames = [((int(frame_base) + v) / 1000, b / 1000, r / 1000, t / 1000) for v, b, r, t in chunks(lines, "DATA", name)]
    positions = [((int(position_base) + t) / 1000, travelled, x / 10) for t, travelled, x in chunks(lines, "POS", name)]
    expected_frames, expected_positions = (int(v) for v in end.strip().split("|")[3:5])
    result = {
        "renderer": renderer,
        "cold_start_ms": int(cold.group(1)) if cold else None,
        "ready_seconds": ready_seconds,
        "notes": notes,
        "complete": len(frames) == expected_frames and len(positions) == expected_positions and len(marks) == len(PATTERNS),
        "patterns": {},
    }
    bounds = marks + [len(positions)]
    for number, pattern in enumerate(PATTERNS[: len(marks)]):
        part = positions[bounds[number] : bounds[number + 1]]
        if not part:
            result["patterns"][pattern] = {"moving_frames": 0}
            continue
        start = part[0][0]
        end_time = positions[bounds[number + 1]][0] if bounds[number + 1] < len(positions) else float("inf")
        result["patterns"][pattern] = statistics(part, [f for f in frames if start <= f[0] < end_time])
    # PDFs also report when the first screen was sharp, and how long pages on
    # screen were not yet in their final state during each pattern.
    drawn = next((line for line in lines if f"LEAFPROBE|DRAWN|{name}|" in line), None)
    if drawn:
        result["first_sharp_ms"] = int(drawn.strip().rsplit("=", 1)[1])
    unfinished = next((line for line in lines if f"LEAFPROBE|UNFINISHED|{name}|" in line), None)
    if unfinished:
        buckets = [tuple(int(v) for v in b.split(":")) for b in unfinished.strip().rsplit("|", 1)[1].split(";") if b]
        for pattern, (total, longest) in zip(PATTERNS, buckets[1:]):
            if pattern in result["patterns"]:
                result["patterns"][pattern]["unfinished_ms"] = total
                result["patterns"][pattern]["longest_unfinished_ms"] = longest
    return result, {"frames": frames, "positions": positions, "marks": marks}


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
        for pattern, stats in summary[name]["patterns"].items():
            print(
                f"{name} {pattern}: {stats.get('smooth_percent')}% smooth, "
                f"{stats.get('missed_refreshes')} missed of {stats.get('moving_frames')}, "
                f"longest wait {stats.get('longest_wait_ms')} ms, travelled {stats.get('travelled_px')} px, "
                f"sideways {stats.get('sideways_px')} px"
                + (f", pages unfinished for {stats['unfinished_ms']} ms" if "unfinished_ms" in stats else ""),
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
