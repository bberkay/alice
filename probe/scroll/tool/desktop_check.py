#!/usr/bin/env python3
"""Checks the probe's window on this desktop: KDE Plasma on Wayland.

    python3 -I tool/desktop_check.py --label wayland [--x11] [--scroll] [--shots DIR]

Opens the Linux build with an EPUB on screen, then uses KWin scripts to resize
the window many times and to move it between the monitors. After every change
the app must report its new size and keep running. Results go to
results/desktop-<label>.json.

Build first: flutter build linux --release
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

APP_ID = "dev.leaf.scroll_probe"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BINARY = os.path.join(HERE, "build", "linux", "x64", "release", "bundle", "scroll_probe")


def run(*command, timeout=20):
    done = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    return (done.stdout + done.stderr).strip()


def outputs():
    """The monitors as (x, y, width, height), the primary one first."""
    text = re.sub(r"\x1b\[[0-9;]*m", "", run("kscreen-doctor", "-o"))
    found = []
    for block in text.split("Output: ")[1:]:
        geometry = re.search(r"Geometry: (\d+),(\d+) (\d+)x(\d+)", block)
        priority = re.search(r"priority (\d+)", block)
        if geometry and "enabled" in block:
            found.append((int(priority.group(1)) if priority else 99, tuple(int(v) for v in geometry.groups())))
    return [geometry for _, geometry in sorted(found)]


class KWin:
    """Runs small KWin scripts, which is how a window is moved on Wayland."""

    def __init__(self):
        self.count = 0
        self.folder = tempfile.mkdtemp(prefix="leaf-kwin-")

    def script(self, body):
        self.count += 1
        name = f"leafprobe{os.getpid()}x{self.count}"
        path = os.path.join(self.folder, name + ".js")
        with open(path, "w") as f:
            f.write(body)
        number = run("qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.loadScript", path, name)
        run("qdbus6", "org.kde.KWin", f"/Scripting/Script{number}", "org.kde.kwin.Script.run")
        run("qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.unloadScript", name)
        os.remove(path)

    def on_window(self, action):
        self.script(
            "for (const w of workspace.windowList()) {"
            # Wayland and X11 windows carry the two names in opposite fields.
            f' if ([w.resourceClass, w.resourceName].some((n) => n == "{APP_ID}" || n == "scroll_probe")) {{ {action} }}'
            "}"
        )

    def place(self, x, y, width, height):
        self.on_window(f"w.frameGeometry = {{x: {x}, y: {y}, width: {width}, height: {height}}};")

    def activate(self):
        self.on_window("workspace.activeWindow = w;")


class App:
    def __init__(self, scroll, x11):
        self.log_path = os.path.join(tempfile.mkdtemp(prefix="leaf-desktop-"), "log.txt")
        env = dict(os.environ, PROBE_AUTO="epub_sel")
        if scroll:
            env["PROBE_SCROLL"] = "1"
        if x11:
            env["GDK_BACKEND"] = "x11"
            # A shell outside the desktop session may not know XWayland's display.
            xwayland = re.search(r"Xwayland (:\d+) -auth (\S+)", run("pgrep", "-a", "Xwayland"))
            if xwayland:
                env["DISPLAY"], env["XAUTHORITY"] = xwayland.groups()
        self.process = subprocess.Popen(
            [BINARY], env=env, stdout=open(self.log_path, "w"), stderr=subprocess.STDOUT, start_new_session=True
        )

    def lines(self):
        with open(self.log_path, errors="replace") as f:
            return f.read().splitlines()

    def wait_for(self, pattern, timeout, start=0):
        """Returns (line index, match) of the first log line from [start] on matching [pattern]."""
        deadline = time.time() + timeout
        regex = re.compile(pattern)
        while time.time() < deadline:
            lines = self.lines()
            for index in range(start, len(lines)):
                match = regex.search(lines[index])
                if match:
                    return index, match
            if self.process.poll() is not None:
                return None
            time.sleep(0.05)
        return None

    def alive(self):
        """The newest counts of frames started and drawn, read twice half a second apart."""
        def newest():
            for line in reversed(self.lines()):
                match = re.search(r"LEAFPROBE\|ALIVE\|(\d+)\|(\d+)", line)
                if match:
                    return len(self.lines()), int(match.group(1)), int(match.group(2))
            return 0, 0, 0
        before = newest()
        time.sleep(1.2)
        after = newest()
        return {"still_logging": after[0] > before[0], "frames_started": after[1] - before[1], "frames_drawn": after[2] - before[2]}

    def socket(self):
        """Which display server the app is connected to, from its open sockets."""
        mine = set()
        folder = f"/proc/{self.process.pid}/fd"
        for name in os.listdir(folder):
            try:
                match = re.match(r"socket:\[(\d+)\]", os.readlink(os.path.join(folder, name)))
            except OSError:
                continue
            if match:
                mine.add(match.group(1))
        connected = set()
        for line in run("ss", "-x").splitlines():
            fields = line.split()
            # Path, own number, "*", number of the other end.
            if len(fields) >= 8 and fields[7] in mine:
                if "wayland-" in fields[4]:
                    connected.add("Wayland")
                if "X11-unix" in fields[4]:
                    connected.add("X11")
        return sorted(connected)

    def scroll_summary(self, seconds):
        """Frames per second and the slowest frame parts over the last [seconds] of scrolling."""
        samples = []
        for line in self.lines():
            match = re.search(r"LEAFPROBE\|ALIVE\|(\d+)\|(\d+)\|([\d.]+)\|([\d.]+)", line)
            if match:
                # Frames started are counted as they happen; the drawn count arrives in batches.
                samples.append((int(match.group(1)), float(match.group(3)), float(match.group(4))))
        samples = samples[-int(seconds * 2):]
        if len(samples) < 2:
            return {}
        return {
            "frames_per_second": round((samples[-1][0] - samples[0][0]) / ((len(samples) - 1) / 2), 1),
            "worst_build_ms": max(sample[1] for sample in samples[1:]),
            "worst_raster_ms": max(sample[2] for sample in samples[1:]),
        }

    def stop(self):
        self.process.terminate()
        try:
            self.process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.process.kill()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True)
    parser.add_argument("--x11", action="store_true", help="run through XWayland instead of Wayland")
    parser.add_argument("--scroll", action="store_true", help="keep the text scrolling during the check")
    parser.add_argument("--shots", help="folder for screenshots of the window; they show book text")
    args = parser.parse_args()

    monitors = outputs()
    kwin = KWin()
    app = App(args.scroll, args.x11)
    report = {"monitors": monitors, "steps": []}

    def shot(name):
        if not args.shots:
            return
        os.makedirs(args.shots, exist_ok=True)
        kwin.activate()
        time.sleep(0.4)
        run("spectacle", "-b", "-n", "-a", "-o", os.path.join(args.shots, f"{args.label}-{name}.png"), timeout=30)

    def step(name, passed, **details):
        report["steps"].append({"step": name, "passed": bool(passed), **details})
        print(("ok   " if passed else "FAIL ") + name + (" " + json.dumps(details) if details else ""), flush=True)
        return passed

    def resize_and_check(x, y, width, height, timeout=3.0):
        """Places the window and waits for the app to report that width."""
        start = len(app.lines())
        began = time.time()
        kwin.place(x, y, width, height)
        # The app reports the area inside the window frame, a few pixels narrower.
        widths = "|".join(str(w) for w in range(width - 8, width + 1))
        found = app.wait_for(rf"LEAFPROBE\|METRICS\|(?:{widths})x(\d+)\|", timeout, start)
        return (round((time.time() - began) * 1000), int(found[1].group(1))) if found else None

    try:
        ready = app.wait_for(r"LEAFPROBE\|READY\|epub_sel", 40)
        info = app.wait_for(r"LEAFPROBE\|INFO\|(.*)", 1)
        if not step("the window opens and shows the book", ready, info=info[1].group(1) if info else None):
            return
        time.sleep(1)
        connected = app.socket()
        step("display server", ("X11" in connected) == args.x11, connected_to=connected)
        if args.scroll:
            # The text starts moving 4 seconds after it appears. Measure it before any resizing.
            time.sleep(11)
            summary = app.scroll_summary(6)
            step("scrolls on its own", summary.get("frames_per_second", 0) > 30, **summary)
        mx, my, mw, mh = monitors[0]
        shot("start")

        # One at a time, each confirmed by the app.
        waits = []
        failed = None
        sizes = [(w, h) for h in (420, 620, 820, 960) for w in (520, 760, 1000, 1240, 1480, 1720)]
        for width, height in sizes:
            result = resize_and_check(mx + 60, my + 40, width, height)
            if result is None:
                failed = (width, height)
                break
            waits.append(result[0])
        step("24 resizes, each confirmed", failed is None, failed_at=failed, slowest_ms=max(waits) if waits else None)

        # Many in a row without waiting, like dragging a window edge.
        for round_number in range(3):
            for i in range(40):
                kwin.place(mx + 60, my + 40, 600 + i * 25, 450 + (i * 11) % 500)
            for i in range(40, 0, -1):
                kwin.place(mx + 60, my + 40, 600 + i * 25, 450 + (i * 11) % 500)
        result = resize_and_check(mx + 60, my + 40, 1111, 777, timeout=6)
        step("240 resizes in a row, then one confirmed", result is not None, wait_ms=result[0] if result else None)
        step("still running after the resizes", app.alive()["still_logging"], **app.alive())
        shot("after-resizes")

        if len(monitors) > 1:
            ox, oy, ow, oh = monitors[1]
            ok = True
            for i in range(4):
                kwin.place(ox + 80, oy + 60, 1000, 700)
                time.sleep(0.5)
                first = resize_and_check(ox + 80, oy + 60, 900 + i * 10, 640)
                if i == 1:
                    shot("other-monitor")
                kwin.place(mx + 80, my + 60, 1000, 700)
                time.sleep(0.5)
                second = resize_and_check(mx + 80, my + 60, 940 + i * 10, 660)
                ok = ok and first is not None and second is not None
            step("moved between the monitors 4 times, resized on each", ok)
            step("still running after the moves", app.alive()["still_logging"], **app.alive())
        if args.scroll:
            # How many frames a second the text scrolls at on each monitor.
            for number, (ox, oy, ow, oh) in enumerate(monitors):
                kwin.place(ox + 80, oy + 60, 1000, 700)
                time.sleep(6)
                step(f"scrolling on monitor {number + 1}", True, at=[ox, oy], **app.scroll_summary(4))
        shot("end")

        # Frame cost seen in the half-second summaries, in milliseconds.
        builds, rasters = [], []
        for line in app.lines():
            match = re.search(r"LEAFPROBE\|ALIVE\|\d+\|\d+\|([\d.]+)\|([\d.]+)", line)
            if match:
                builds.append(float(match.group(1)))
                rasters.append(float(match.group(2)))
        report["worst_build_ms"] = max(builds) if builds else None
        report["worst_raster_ms"] = max(rasters) if rasters else None
        report["other_output"] = [line for line in app.lines() if "LEAFPROBE|" not in line and line.strip()][:20]
    finally:
        app.stop()
        shutil.rmtree(os.path.dirname(app.log_path), ignore_errors=True)
        shutil.rmtree(kwin.folder, ignore_errors=True)
        os.makedirs(os.path.join(HERE, "results"), exist_ok=True)
        with open(os.path.join(HERE, "results", f"desktop-{args.label}.json"), "w") as f:
            json.dump(report, f, indent=1)
    print("worst build", report.get("worst_build_ms"), "ms, worst raster", report.get("worst_raster_ms"), "ms")
    if report.get("other_output"):
        print("other output:", *report["other_output"][:8], sep="\n  ")
    sys.exit(0 if all(s["passed"] for s in report["steps"]) else 1)


if __name__ == "__main__":
    main()
