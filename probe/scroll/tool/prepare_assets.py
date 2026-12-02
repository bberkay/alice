#!/usr/bin/env python3
"""Builds the probe's test content from the owner's books.

Everything is written under assets, which is git-ignored, so book content
never enters the repository. The reading font is downloaded on first run.

    python3 -I tool/prepare_assets.py ~/Books
"""
import json
import os
import re
import shutil
import sys
import unicodedata
import urllib.request
import zipfile
from html.parser import HTMLParser
from urllib.parse import unquote
from xml.etree import ElementTree as ET

# Output name -> start of the file name in the books folder.
EPUBS = {
    "epub_tr": "George Orwell - Bin Dokuz",
    "epub_long": "Friedrich Nietzsche - Deccal",
}
PDFS = {
    "pdf_scan": "sartre varl",
    "pdf_scan2": "Popol Vuh",
    "pdf_text": "Addiction by Design",
}
# Literata, under the SIL Open Font License, from the Google Fonts repository.
FONT_SOURCE = "https://raw.githubusercontent.com/google/fonts/main/ofl/literata/"
FONTS = {
    "Literata.ttf": "Literata%5Bopsz%2Cwght%5D.ttf",
    "Literata-Italic.ttf": "Literata-Italic%5Bopsz%2Cwght%5D.ttf",
}

BLOCK = {
    "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "section",
    "body", "td", "tr", "table", "ul", "ol", "hr", "aside", "figure", "figcaption",
    "dt", "dd", "center", "pre",
}
HEADING = {"h1", "h2", "h3", "h4", "h5", "h6"}
ITALIC = {"i", "em", "cite"}
BOLD = {"b", "strong"}
SKIP = {"script", "style", "head"}


class Blocks(HTMLParser):
    """Turns one XHTML chapter into blocks of styled runs."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.blocks = []
        self.runs = []
        self.kind = "p"
        self.italic = 0
        self.bold = 0
        self.skip = 0

    def flags(self):
        return (1 if self.italic else 0) | (2 if self.bold else 0)

    def flush(self):
        merged = []
        for text, flags in self.runs:
            if merged and merged[-1][1] == flags:
                merged[-1][0] += text
            else:
                merged.append([text, flags])
        if merged:
            merged[0][0] = merged[0][0].lstrip()
            merged[-1][0] = merged[-1][0].rstrip()
            merged = [run for run in merged if run[0]]
        if merged:
            self.blocks.append({"k": self.kind, "r": merged})
        self.runs = []
        self.kind = "p"

    def handle_starttag(self, tag, attrs):
        if tag in SKIP:
            self.skip += 1
        elif tag in BLOCK:
            self.flush()
            if tag in HEADING:
                self.kind = tag
        elif tag in ITALIC:
            self.italic += 1
        elif tag in BOLD:
            self.bold += 1
        elif tag == "br":
            self.runs.append(["\n", self.flags()])

    def handle_endtag(self, tag):
        if tag in SKIP:
            self.skip = max(0, self.skip - 1)
        elif tag in BLOCK:
            self.flush()
        elif tag in ITALIC:
            self.italic = max(0, self.italic - 1)
        elif tag in BOLD:
            self.bold = max(0, self.bold - 1)

    def handle_data(self, data):
        if self.skip:
            return
        data = re.sub(r"[ \t\r\n\f]+", " ", data)
        if data:
            self.runs.append([data, self.flags()])


def local(tag):
    return tag.split("}")[-1]


def epub_blocks(path):
    with zipfile.ZipFile(path) as z:
        container = ET.fromstring(z.read("META-INF/container.xml"))
        opf_path = next(e.attrib["full-path"] for e in container.iter() if local(e.tag) == "rootfile")
        opf = ET.fromstring(z.read(opf_path))
        base = os.path.dirname(opf_path)
        manifest = {e.attrib["id"]: e.attrib["href"] for e in opf.iter() if local(e.tag) == "item"}
        spine = [e.attrib["idref"] for e in opf.iter() if local(e.tag) == "itemref"]
        names = set(z.namelist())
        blocks = []
        for item in spine:
            name = os.path.normpath(os.path.join(base, manifest[item])).replace("\\", "/")
            if name not in names:
                name = unquote(name)
            parser = Blocks()
            parser.feed(z.read(name).decode("utf-8", "replace"))
            parser.close()
            parser.flush()
            blocks.extend(parser.blocks)
        return blocks


def find(folder, start):
    start = unicodedata.normalize("NFC", start)
    for name in sorted(os.listdir(folder)):
        if unicodedata.normalize("NFC", name).startswith(start):
            return os.path.join(folder, name)
    sys.exit(f"No file starting with {start!r} in {folder}")


def main():
    books = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/Books")
    assets = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets")
    out = os.path.join(assets, "books")
    os.makedirs(out, exist_ok=True)
    os.makedirs(os.path.join(assets, "fonts"), exist_ok=True)
    for name, source in FONTS.items():
        target = os.path.join(assets, "fonts", name)
        if not os.path.exists(target):
            urllib.request.urlretrieve(FONT_SOURCE + source, target)
            print(f"{name}: downloaded")
    for name, start in EPUBS.items():
        blocks = epub_blocks(find(books, start))
        sizes = [sum(len(run[0]) for run in block["r"]) for block in blocks]
        with open(os.path.join(out, name + ".json"), "w", encoding="utf-8") as f:
            json.dump({"id": name, "blocks": blocks}, f, ensure_ascii=False, separators=(",", ":"))
        print(f"{name}: {len(blocks)} blocks, {sum(sizes)} characters, longest block {max(sizes)}")
    for name, start in PDFS.items():
        source = find(books, start)
        shutil.copyfile(source, os.path.join(out, name + ".pdf"))
        print(f"{name}: {os.path.getsize(source) // 1024} KB")


if __name__ == "__main__":
    main()
