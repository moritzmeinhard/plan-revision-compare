"""Exercise the full-sheet fallback and the limits of classifying a PDF text box."""
import argparse
import ctypes
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile

import pypdfium2 as pdfium
from PIL import ImageChops
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase.pdfmetrics import stringWidth
from reportlab.pdfgen.canvas import Canvas


def plan(path, revision, case):
    output = Canvas(str(path), pagesize=(640, 460), invariant=1)
    if case == "rotated":
        output.setPageRotation(180)
    output.setLineWidth(2)
    output.rect(46, 80, 440, 290)
    for column in range(6):
        output.rect(60 + 65 * column, 110, 30, 180 - column * 15)
    output.drawString(55, 390, "Sheet A-101")
    output.setFont("Helvetica", 12)
    output.drawString(450, 49, f"Revision {revision:02}")
    if case == "ambiguous":
        output.drawString(260, 210, f"Revision {revision:02}")
    if case in ("stroke", "mixed") and revision == 2:
        digit_x = 450 + stringWidth("Revision 0", "Helvetica", 12)
        output.rect(digit_x + 1.5, 52, 1, 1.4, stroke=0, fill=1)
    if case in ("mixed", "scan"):
        output.line(325 + 18 * revision, 155, 325 + 18 * revision, 262)
        output.drawString(515, 273, "FD30" if revision == 1 else "FD60")
        output.setFont("Helvetica", 6)
        output.drawString(623, 156, "900" if revision == 1 else "950")
    output.save()
    if case == "scan":
        with pdfium.PdfDocument(path) as document:
            pixels = document[0].render(scale=2).to_pil().copy()
        scan = Canvas(str(path), pagesize=(640, 460), invariant=1)
        scan.drawImage(ImageReader(pixels), 0, 0, 640, 460)
        scan.save()


def field_image(path, revision, remove_label):
    with pdfium.PdfDocument(path) as document:
        page = document[0]
        text = page.get_textpage()
        label = f"Revision {revision:02}"
        assert text.get_text_range().splitlines().count(label) == 1
        start, length = text.search(label).get_next()
        box = text.get_charbox(start + length - 1, loose=True)
        if remove_label:
            candidates = [obj for obj in page.get_objects(filter=[pdfium.raw.FPDF_PAGEOBJ_TEXT], textpage=text)
                          if obj.extract() == label]
            assert len(candidates) == 1
            text.close()
            page.remove_obj(candidates[0])
            candidates[0].close()
        image = page.render(scale=4).to_pil().convert("L")
        return image, box


def check_text_attribution(folder, residual_expected):
    old, new = sorted(folder.glob("Focus*.pdf"))
    for remove in (False, True):
        before, box_a = field_image(old, 1, remove)
        after, box_b = field_image(new, 2, remove)
        assert box_a == box_b, (box_a, box_b)
        delta = ImageChops.difference(before, after).getbbox()
        assert bool(delta) == (not remove or residual_expected)
        if delta:
            left, bottom, right, top = box_a
            assert delta[0] >= int(left * 4) and delta[2] <= int(right * 4) + 1
            assert delta[1] >= int((460 - top) * 4) and delta[3] <= int((460 - bottom) * 4) + 1


def check_report(path):
    raw = pdfium.raw
    with pdfium.PdfDocument(path) as document:
        routes = []
        codes = set()
        for index in range(len(document)):
            page = document[index]
            text = page.get_textpage()
            if index == 1:
                codes = set(re.findall(r"F\d+", text.get_text_range()))
            cursor, link = ctypes.c_int(), raw.FPDF_LINK()
            while raw.FPDFLink_Enumerate(page.raw, ctypes.byref(cursor), ctypes.byref(link)):
                dest = raw.FPDFLink_GetDest(document.raw, link)
                if not dest:
                    dest = raw.FPDFAction_GetDest(document.raw, raw.FPDFLink_GetAction(link))
                assert dest
                target = raw.FPDFDest_GetDestPageIndex(document.raw, dest)
                assert 0 <= target < len(document)
                rect = raw.FS_RECTF()
                assert raw.FPDFLink_GetAnnotRect(link, ctypes.byref(rect))
                label = text.get_text_bounded(rect.left, rect.bottom, rect.right, rect.top).strip()
                # The marker can overlap selectable drawing text.
                matches = re.findall(r"F\d+", label)
                if index > 0 and matches:
                    assert len(matches) == 1, label
                    routes.append((matches[0], index, target))
        assert codes and codes == {code for code, _, _ in routes}
        for code in codes:
            destinations = [target for label, src, target in routes if src == 1 and label == code]
            assert len(destinations) == 1 and destinations[0] > 1
            assert (code, destinations[0], 1) in routes
        return len(codes)


def verify(root, worker):
    for case in ("isolated", "stroke", "mixed", "ambiguous", "rotated", "scan"):
        folder = root / case
        folder.mkdir()
        sources = [folder / f"Focus REV-{revision}.pdf" for revision in (1, 2)]
        for revision, source in enumerate(sources, 1):
            plan(source, revision, case)
        if case in ("isolated", "stroke"):
            check_text_attribution(folder, residual_expected=case == "stroke")
        hashes = [hashlib.sha256(source.read_bytes()).digest() for source in sources]
        run = subprocess.run([worker, *sources], check=True, capture_output=True, text=True, timeout=100,
                             env=dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(root / "settings")))
        count = check_report(Path(run.stdout.strip()))
        expected = {"isolated": 1, "stroke": 1, "mixed": 5, "ambiguous": 2, "rotated": 1, "scan": 4}
        assert count == expected[case], (case, count)
        assert hashes == [hashlib.sha256(source.read_bytes()).digest() for source in sources]
        print(f"{case}: {count} linked primary findings")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worker", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.output:
        args.output.mkdir(parents=True, exist_ok=False)
        verify(args.output.resolve(), args.worker.resolve(strict=True))
    else:
        with tempfile.TemporaryDirectory() as directory:
            verify(Path(directory), args.worker.resolve(strict=True))
