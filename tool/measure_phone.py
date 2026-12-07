#!/usr/bin/env python3
"""Measures the real app on the phone: how long it takes to start, to add a
book and to open one, and how evenly it scrolls under a finger.

    python3 -I tool/measure_phone.py --serial <phone address>:<port> --books ~/Books --label m2

Which books are measured is said by size: --epub 1,mid --pdf 1,2,mid takes the
largest EPUB and a middling one, and the two largest PDFs and a middling one.

The diagnostics build is installed as its own app, "Alice test", so the Alice
that is read with and its library are left alone. The phone has to be unlocked
and stay awake. The books are copied to that app's own folder on the phone and
stay in its library afterwards, for trying it by hand.

Numbers go to measurements/<label>.json. They hold sizes and times, never
titles or text.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKAGE = "io.github.bberkay.alice.diag"
INBOX = f"/sdcard/Android/data/{PACKAGE}/files/inbox"
APK = os.path.join(ROOT, "build/app/outputs/flutter-apk/app-release.apk")
FLUTTER = os.environ.get("FLUTTER") or shutil.which("flutter") or os.path.expanduser("~/.local/share/flutter/bin/flutter")
FRAME_MS = 1000 / 60


class Phone:
    def __init__(self, serial):
        adb = os.environ.get("ADB") or shutil.which("adb") or os.path.expanduser("~/.local/share/android-sdk/platform-tools/adb")
        self.base = [adb, "-s", serial]

    def adb(self, *args, timeout=300):
        done = subprocess.run(self.base + list(args), capture_output=True, text=True, timeout=timeout)
        return (done.stdout + done.stderr).replace("\r", "")

    def shell(self, command, timeout=300):
        return self.adb("shell", command, timeout=timeout)

    def log_lines(self):
        lines = self.adb("logcat", "-d", "-v", "raw", "-s", "flutter:V").splitlines()
        return [line.split("ALICE|", 1)[1] for line in lines if "ALICE|" in line]

    def wait_for(self, pattern, timeout):
        """Returns the first log line of the app matching [pattern], or None."""
        deadline = time.time() + timeout
        regex = re.compile(pattern)
        while time.time() < deadline:
            for line in self.log_lines():
                if regex.search(line):
                    return line
            time.sleep(0.4)
        return None

    def size(self):
        match = re.search(r"(\d+)x(\d+)", self.shell("wm size"))
        return int(match.group(1)), int(match.group(2))

    def density(self):
        return int(re.findall(r"(\d+)", self.shell("wm density"))[-1]) / 160

    def usable(self):
        power = self.shell("dumpsys power")
        window = self.shell("dumpsys window")
        return "mWakefulness=Awake" in power and "isKeyguardShowing=true" not in window

    def start(self):
        """Starts the app from nothing. Returns what Android says it took, in milliseconds."""
        self.shell(f"am force-stop {PACKAGE}")
        self.adb("logcat", "-c")
        try:
            started = self.shell(f"am start -W -n {PACKAGE}/io.github.bberkay.alice.MainActivity", timeout=40)
        except subprocess.TimeoutExpired:
            # Android waits for the app's first picture, which never comes with the screen off.
            sys.exit("The app did not come up: " + self.trouble())
        match = re.search(r"TotalTime: (\d+)", started)
        return int(match.group(1)) if match else None

    def trouble(self):
        """Why nothing happens on the phone, as far as can be told from here."""
        if not self.usable():
            return "the phone went to sleep or was locked. Unlock it, keep its screen on, and run this again."
        return "the phone is awake and unlocked, so the fault is in the app or in this tool."


def build():
    env = dict(os.environ, ALICE_DIAGNOSTICS="1")
    env.pop("ARGV0", None)
    command = [FLUTTER, "build", "apk", "--release", "--target-platform", "android-arm64"]
    command.append("--dart-define=ALICE_DIAGNOSTICS=true")
    done = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit(done.stdout[-3000:] + done.stderr[-3000:])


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
        # Diagonal and sideways drags, which must not cost anything.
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

    [positions] holds (time, distance travelled) for every frame drawn and
    [frames] holds (vsync, build, raster, total); times are in milliseconds.

    A frame counts as moving when the text moved in it. Between two moving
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
    result = {
        "moving_frames": moving,
        "missed_refreshes": missed,
        "smooth_percent": round(100 * moving / (moving + missed), 1) if moving else None,
        "longest_wait_ms": round(longest, 1),
        "travelled_px": round(positions[-1][1] - positions[0][1]) if positions else 0,
    }
    if frames:
        result.update(
            {
                "frames": len(frames),
                "slow_build": sum(1 for f in frames if f[1] > FRAME_MS),
                "slow_raster": sum(1 for f in frames if f[2] > FRAME_MS),
                "build_ms": spread([f[1] for f in frames]),
                "raster_ms": spread([f[2] for f in frames]),
                "slowest": sorted(((round(f[1], 1), round(f[2], 1)) for f in frames), key=sum, reverse=True)[:3],
            }
        )
    return result


def chunks(lines, kind, name):
    found = {}
    for line in lines:
        match = re.match(rf"{kind}\|{name}\|(\d+)\|(.*)", line)
        if match:
            found[int(match.group(1))] = match.group(2)
    entries = []
    for key in sorted(found):
        entries.extend(tuple(int(v) for v in entry.split(",")) for entry in found[key].split(";") if entry)
    return entries


def push(phone, files):
    phone.shell(f"mkdir -p {INBOX}")
    for path in files:
        # Under its own name, because that is what a PDF is called in the library.
        said = phone.adb("push", path, f"{INBOX}/{os.path.basename(path)}", timeout=900)
        if "pushed" not in said:
            sys.exit("A book could not be copied to the phone: " + said.strip()[-300:])


def mark(lines, what):
    """The words and the time of the first mark that starts with [what], or None."""
    for line in lines:
        if line.startswith(f"MARK|{what}"):
            words, time = line.split("|")[1:3]
            return words[len(what):].strip(), float(time)
    return None


def measure_book(phone, path, width, height, first, only=None, flags=""):
    """Adds one book to an empty library, then opens it once per pattern."""
    phone.shell(f"pm clear {PACKAGE}")
    push(phone, [path])
    if flags:
        phone.shell(f"echo {flags} > {os.path.dirname(INBOX)}/flags.txt")
    phone.start()
    imported = phone.wait_for(r"^IMPORTED\|", 120)
    if imported is None or phone.wait_for(r"^INBOX\|", 30) is None:
        return {"error": "the book was not added: " + phone.trouble()}
    pdf = path.lower().endswith(".pdf")
    result = {
        "format": "pdf" if pdf else "epub",
        "size_kb": os.path.getsize(path) // 1024,
        "add_ms": float(imported.split("|")[1]),
        "patterns": {},
    }
    time.sleep(1.0)
    play(phone, result, width, height, first, pdf, only)
    return result


def measure_library(phone, width, height, flags=""):
    """Flicks and drags the library's covers up and down, in the library as it is, and says how evenly they moved."""
    switches = f"{os.path.dirname(INBOX)}/flags.txt"
    phone.shell(f"echo library,{flags} > {switches}")
    try:
        android = phone.start()
        first = phone.wait_for(r"^FIRST_FRAME\|", 30)
        if first is None or phone.wait_for(r"^RECORDING\|library", 15) is None:
            return {"error": "the app did not start: " + phone.trouble()}
        time.sleep(1.5)
        x = width // 2
        low, high = int(height * 0.76), int(height * 0.28)
        phone.shell(
            f"for i in 1 2 3; do input swipe {x} {low} {x} {high} 180; sleep 0.8; done; "
            f"for i in 1 2 3; do input swipe {x} {high} {x} {low} 180; sleep 0.8; done; "
            f"for i in 1 2 3; do input swipe {x} {low} {x} {high} 1000; done; "
            f"for i in 1 2 3; do input swipe {x} {high} {x} {low} 1000; done"
        )
        time.sleep(1.0)
        # Leaving the app is what makes it write the frames out.
        phone.shell("input keyevent KEYCODE_HOME")
        if phone.wait_for(r"^END\|library\|", 60) is None:
            return {"error": "nothing was written"}
        lines = phone.log_lines()
        base = next(line for line in lines if line.startswith("BASE|library|")).split("|")
        shift = (int(base[3]) - int(base[2])) / 1000
        frames = [(v / 1000, b / 1000, r / 1000, t / 1000) for v, b, r, t in chunks(lines, "DATA", "library")]
        positions = [(t / 1000 + shift, y) for t, y in chunks(lines, "POS", "library")]
        stats = statistics(positions, frames)
        stats["start_ms"] = {"android": android, "first_frame": float(first.split("|")[1])}
        stats["slow_frames"] = [line.split("|", 2)[2] for line in lines if line.startswith("SLOW|library|")]
        return stats
    finally:
        phone.shell(f"rm -f {switches}")


def measure_in_place(phone, width, height, tile, pdf, only=None, flags=""):
    """Measures the book whose cover is at [tile] in the library as it is. Nothing is cleared."""
    switches = f"{os.path.dirname(INBOX)}/flags.txt"
    phone.shell(f"echo {flags} > {switches}" if flags else f"rm -f {switches}")
    phone.start()
    if phone.wait_for(r"^FIRST_FRAME\|", 30) is None:
        return {"error": "the app did not start: " + phone.trouble()}
    result = {"format": "pdf" if pdf else "epub", "flags": flags, "patterns": {}}
    time.sleep(1.5)
    play(phone, result, width, height, tile, pdf, only)
    phone.shell(f"rm -f {switches}")
    return result


def play(phone, result, width, height, tile, pdf, only):
    """Opens the book at [tile] once per pattern and writes what was measured into [result]."""
    plays = dict(patterns(width, height))
    if pdf:
        # Opened and left alone: the place must still be the same afterwards.
        plays["untouched"] = "sleep 3"
    if only:
        plays = {name: swipes for name, swipes in plays.items() if name in only}
    for number, (name, swipes) in enumerate(plays.items(), start=1):
        phone.adb("logcat", "-c")
        phone.shell(f"input tap {tile[0]} {tile[1]}")
        opened = phone.wait_for(r"^OPEN\|", 30)
        if opened is None:
            result["patterns"][name] = {"error": "the book did not open"}
            break
        # A PDF is open once its pages are drawn sharp, which a scan takes a while over.
        drawn = phone.wait_for(r"^MARK\|pdf drawn\|", 90) if pdf else None
        time.sleep(1.5)
        phone.shell(swipes)
        time.sleep(1.0)
        phone.shell("input keyevent KEYCODE_BACK")
        recording = f"read{number}"
        if phone.wait_for(rf"^END\|{recording}\|", 60) is None:
            result["patterns"][name] = {"error": "nothing was written"}
            break
        lines = phone.log_lines()
        base = next(line for line in lines if line.startswith(f"BASE|{recording}|")).split("|")
        shift = (int(base[3]) - int(base[2])) / 1000
        frames = [(v / 1000, b / 1000, r / 1000, t / 1000) for v, b, r, t in chunks(lines, "DATA", recording)]
        positions = [(t / 1000 + shift, y) for t, y in chunks(lines, "POS", recording)]
        stats = statistics(positions, frames)
        total, build_ms, raster_ms = (float(v) for v in opened.split("|")[1:4])
        stats["open_ms"] = {"total": total, "build": build_ms, "raster": raster_ms}
        # Each slow frame with what it had to do: build and raster times,
        # whether the text was moving, blocks and characters newly set, the
        # longest block among them, and anything else that happened.
        stats["slow_frames"] = [line.split("|", 2)[2] for line in lines if line.startswith(f"SLOW|{recording}|")]
        if pdf:
            ready, picture = mark(lines, "pdf ready"), mark(lines, "picture shown")
            stats["open_ms"]["ready"] = ready[1] if ready else None
            stats["open_ms"]["drawn"] = float(drawn.split("|")[2]) if drawn else None
            stats["open_ms"]["picture"] = picture[1] if picture else None
            # How long pages on screen were not yet sharp: in all, and the longest stretch.
            unfinished = next((line for line in lines if line.startswith(f"UNFINISHED|{recording}|")), None)
            if unfinished:
                total_ms, longest_ms = unfinished.split("|")[2:4]
                stats["not_sharp_ms"] = {"total": int(total_ms), "longest": int(longest_ms)}
            came, left = mark(lines, "place"), mark(lines, "left at")
            if name == "untouched" and came and left:
                # A page and ten thousandths of it; a hair of a difference is the same place.
                (page, part), (page_left, part_left) = (tuple(map(int, words.split())) for words in (came[0], left[0]))
                stats["place_kept"] = page == page_left and abs(part - part_left) <= 30
                stats["place"] = {"opened": came[0], "left": left[0]}
        result["patterns"][name] = stats
        time.sleep(0.8)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--books", default=os.path.expanduser("~/Books"))
    parser.add_argument("--label", default="run")
    parser.add_argument("--epub", default="1,mid", help="which EPUBs to measure, by size: 1 is the largest")
    parser.add_argument("--pdf", default="1,2,mid", help="which PDFs to measure, by size")
    parser.add_argument("--no-build", action="store_true", help="install the APK that is already built")
    parser.add_argument("--patterns", default="", help="only these patterns, such as read,untouched")
    parser.add_argument("--flags", default="", help="switches for the app to try, such as nolinks")
    parser.add_argument("--books-only", action="store_true", help="skip adding every book and timing the start")
    parser.add_argument("--tile", default="", help="measure the book whose cover is at X,Y on the screen, in the library as it is")
    parser.add_argument("--tile-is-pdf", action="store_true", help="the book at --tile is a PDF")
    parser.add_argument("--library", action="store_true", help="measure the scrolling of the covers, in the library as it is")
    arguments = parser.parse_args()

    phone = Phone(arguments.serial)
    if not phone.usable():
        sys.exit("The phone is asleep or locked. Unlock it and keep it awake, then run this again.")
    def of_kind(ending):
        names = (name for name in os.listdir(arguments.books) if name.lower().endswith(ending))
        return sorted((os.path.join(arguments.books, name) for name in names), key=os.path.getsize, reverse=True)

    def picked(files, which):
        chosen = []
        for word in filter(None, which.split(",")):
            index = len(files) // 2 if word == "mid" else int(word) - 1
            if 0 <= index < len(files) and files[index] not in chosen:
                chosen.append(files[index])
        return chosen

    epubs, pdfs = of_kind(".epub"), of_kind(".pdf")
    books = epubs + pdfs
    if not books:
        sys.exit(f"No books in {arguments.books}.")
    if not arguments.no_build:
        build()
    print(phone.adb("install", "-r", APK).strip().splitlines()[-1])

    width, height = phone.size()
    if arguments.library:
        print(json.dumps(measure_library(phone, width, height, arguments.flags)))
        return
    if arguments.tile:
        tile = tuple(int(part) for part in arguments.tile.split(","))
        only = set(filter(None, arguments.patterns.split(",")))
        measured = measure_in_place(phone, width, height, tile, arguments.tile_is_pdf, only, arguments.flags)
        print(json.dumps(measured))
        return
    # The middle of the first cover of the grid, which is the only one when
    # the library holds one book.
    first = (round(66 * phone.density()), round(160 * phone.density()))
    results = {"device": phone.shell("getprop ro.product.model").strip(), "books": [], "all": {}}

    for path in picked(epubs, arguments.epub) + picked(pdfs, arguments.pdf):
        if not phone.usable():
            sys.exit("The phone went to sleep or was locked.")
        only = set(filter(None, arguments.patterns.split(",")))
        measured = measure_book(phone, path, width, height, first, only=only, flags=arguments.flags)
        results["books"].append(measured)
        print(json.dumps(measured))

    folder = os.path.join(ROOT, "measurements")
    os.makedirs(folder, exist_ok=True)

    def write():
        with open(os.path.join(folder, f"{arguments.label}.json"), "w") as file:
            json.dump(results, file, indent=1)
            file.write("\n")

    if arguments.books_only:
        return write()

    # Every book, the way the library will be: how long each takes to add,
    # then how long the app takes to start with all of them in it.
    phone.shell(f"pm clear {PACKAGE}")
    push(phone, books)
    phone.start()
    done = phone.wait_for(r"^INBOX\|", 600)
    added = [line.split("|") for line in phone.log_lines() if line.startswith("IMPORTED|")]
    results["all"]["added"] = [{"size_kb": int(size) // 1024, "add_ms": float(ms)} for _, ms, size, *_ in added]
    results["all"]["books"] = len(books)
    results["all"]["failed"] = sum(1 for line in phone.log_lines() if line.startswith("IMPORT_FAILED|"))
    results["all"]["complete"] = done is not None
    starts = []
    for _ in range(3):
        android = phone.start()
        first = phone.wait_for(r"^FIRST_FRAME\|", 30)
        starts.append({"android_ms": android, "first_frame_ms": float(first.split("|")[1]) if first else None})
        time.sleep(1.5)
    results["all"]["starts"] = starts
    print(json.dumps(results["all"]))

    write()


if __name__ == "__main__":
    main()
