"""Verify text captions without altering the underlying finding inventory."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import pypdfium2 as pdfium
from reportlab.pdfgen.canvas import Canvas

from revision_review import check_report, plan


def ambiguous(path, rev):
    canvas = Canvas(str(path), pagesize=(640, 460))
    canvas.setLineWidth(2)
    canvas.rect(46, 80, 440, 290)
    for column in range(6):
        canvas.rect(60 + 65 * column, 110, 30, 180 - 15 * column)
    canvas.drawString(55, 390, "Sheet A-101")
    canvas.setFont("Helvetica", 12)
    canvas.drawString(450, 49, f"Revision {rev:02}")
    canvas.drawString(450, 49, "OVERLAPPING RECORD")
    canvas.save()


def verify(worker, root):
    root.mkdir(exist_ok=False)
    settings = root / "settings"
    settings.mkdir()
    for case, filtered in [
        ("isolated", False), ("mixed", False), ("stroke", False),
        ("rotated", False), ("scan", False), ("overlap", False), ("mixed", True),
    ]:
        folder = root / (case + ("-ignore" if filtered else ""))
        folder.mkdir()
        sources = [folder / f"Drawing REV-{rev}.pdf" for rev in (1, 2)]
        for rev, source in enumerate(sources, 1):
            if case == "overlap":
                ambiguous(source, rev)
            else:
                plan(source, rev, case)
        before = [hashlib.sha256(path.read_bytes()).digest() for path in sources]
        (settings / "Report.json").write_text(json.dumps({"ignorePDFText": filtered}))
        report = Path(subprocess.run(
            [worker, *sources], check=True, capture_output=True, text=True, timeout=100,
            env=dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(settings)),
        ).stdout.strip())
        with pdfium.PdfDocument(report) as doc:
            contents = "\n".join(page.get_textpage().get_text_range() for page in doc)
        expected = {
            "isolated": ("Revision 01", "Revision 02"),
            "mixed": ("FD30", "FD60", "900", "950"),
        }.get(case, ()) if not filtered else ()
        assert contents.count("PDF text:") == len(expected), (case, filtered, contents)
        for value in expected:
            assert f"PDF text: {value}" in contents, (case, value, contents)
        assert before == [hashlib.sha256(path.read_bytes()).digest() for path in sources]
        if "Detail Views" in contents:
            assert check_report(report) >= 1
        print(f"{folder.name}: {len(expected)} captions", flush=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as location:
        verify(Path(sys.argv[1]).resolve(strict=True), Path(location) / "readout")
