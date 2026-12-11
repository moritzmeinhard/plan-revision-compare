"""Verify text filtering through either real worker, including report notices and links."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

import pypdfium2 as pdfium
from reportlab.pdfgen.canvas import Canvas
from revision_review import check_report, plan


def special(path, revision, case):
    canvas = Canvas(str(path), pagesize=(640, 460), invariant=1)
    if case == "labels":
        canvas.drawString(55, 390, "Sheet A-101")
        for row in range(10):
            canvas.drawString(75 + (row % 3) * 28, 330 - row * 22, f"Note {row + 1}. Refer to the door schedule and detail drawings.")
    else:
        canvas.rect(50, 80, 460, 315)
        for column in range(8):
            canvas.rect(65 + column * 50, 120, 25, 140 - column * 8)
    if case == "form":
        canvas.beginForm("Field")
    if case == "clipped":
        clip = canvas.beginPath()
        clip.rect(58, 30, 550, 380)
        canvas.clipPath(clip, stroke=0)
    if case == "text-clip":
        clip_text = canvas.beginText(50, 80)
        clip_text.setTextRenderMode(7)
        clip_text.textOut("CLIP")
        canvas.saveState()
        canvas.drawText(clip_text)
        canvas.rect(45, 70, 120, 45, fill=1)
        canvas.restoreState()
    if case == "knockout":
        canvas.rect(40, 30, 120, 40, fill=1)
        canvas.setFillColorRGB(1, 1, 1)
    if case == "transform":
        canvas.translate(20, 10)
        canvas.rotate(8)
    if case == "adjacent" and revision == 2:
        canvas.line(125, 45, 136, 52)
    if case == "outline":
        # A letter L drawn entirely from filled vector rectangles.
        canvas.rect(60, 42, 3, 18, fill=1)
        canvas.rect(60, 42, 8 + 4 * revision, 3, fill=1)
    else:
        canvas.drawString(55, 45, f"Revision {revision:02}")
    if case == "form":
        canvas.endForm()
        canvas.doForm("Field")
    canvas.save()


def check(worker, root):
    root.mkdir(parents=True, exist_ok=False)
    settings = root / "settings"
    settings.mkdir()
    for case, filtered, expected in [
        ("isolated", True, 0), ("stroke", True, 1), ("mixed", True, 3),
        ("scan", False, 4), ("outline", False, 1), ("form", False, 1),
        ("knockout", False, 1), ("clipped", False, 1), ("text-clip", False, 1), ("transform", True, 0),
        ("labels", True, 0), ("adjacent", True, 1), ("mixed-source", False, 1),
    ]:
        folder = root / case
        folder.mkdir()
        sources = [folder / f"Drawing REV-{rev}.pdf" for rev in (1, 2)]
        for revision, source in enumerate(sources, 1):
            if case in ("isolated", "stroke", "mixed", "scan"):
                plan(source, revision, case)
            else:
                special(source, revision, ("form" if revision == 2 else "plain") if case == "mixed-source" else case)
        hashes = [hashlib.sha256(path.read_bytes()).digest() for path in sources]
        for enabled in (False, True):
            options = {"includeUnchanged": True}
            if enabled:
                options["ignorePDFText"] = True
            config = settings / "Report.json"
            config.write_text(json.dumps(options))
            result = subprocess.run([worker, *sources], capture_output=True, check=True, text=True, timeout=100,
                                    env=dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(settings)))
            report = Path(result.stdout.strip())
            with pdfium.PdfDocument(report) as doc:
                texts = [page.get_textpage().get_text_range() for page in doc]
            assert all(("Geometry review only" in text) == enabled for text in texts), (case, texts)
            if enabled:
                notice = "PDF text omitted" if filtered else "Full comparison: text not separated"
                assert notice in texts[0], (case, texts[0])
            count = check_report(report) if any("Detail Views" in text for text in texts) else 0
            if enabled:
                assert count == expected, (case, count, texts[0])
                if expected == 0:
                    assert "No visible geometry differences" in texts[0]
            else:
                assert count > 0, (case, texts[0])
            assert hashes == [hashlib.sha256(path.read_bytes()).digest() for path in sources]
            assert json.loads(config.read_text()) == options
            print(case, "on" if enabled else "off", count, flush=True)


if __name__ == "__main__":
    check(Path(sys.argv[1]).resolve(strict=True), Path(sys.argv[2]).resolve())
