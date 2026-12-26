"""A0 linework and fine labels must survive zooming in both workers."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import pypdfium2 as pdf
from reportlab.lib.pagesizes import A0, landscape
from reportlab.pdfgen.canvas import Canvas


def drawing(path, revision):
    width, height = landscape(A0)
    page = Canvas(str(path), pagesize=(width, height), invariant=1)
    page.setLineWidth(4)
    page.rect(80, 80, width - 160, height - 160)
    for i in range(18):
        for j in range(12):
            x, y = 150 + i * 170, 165 + j * 170
            page.setLineWidth(2.4)
            page.rect(x, y, 162, 165)
            page.setLineWidth(0.25)
            for k in range(18):
                page.line(x + 10 + k * 4, y + 12, x + 10 + k * 4, y + 62)
            page.setFont("Helvetica", 6)
            page.drawString(x + 10, y + 70, f"GRID-{i:02}-{j:02}  6.00 m")
            page.setFont("Helvetica", 9)
            page.drawString(x + 10, y + 82, f"ROOM {i * 12 + j}")
            page.setLineWidth(3)
            page.line(x + 97, y + 5, x + 97, y + 50)
            if (i, j) in [(6, 8), (12, 4)]:
                page.setLineWidth(4)
                page.rect(x + 10, y + 100, 65 if revision == 1 else 115, 45)
    page.setFont("Helvetica", 18)
    page.drawString(3000, 40, "Sheet A-101")
    page.save()


def verify(worker, root):
    files = [root / f"A0 REV-{i}.pdf" for i in (1, 2)]
    for i, path in enumerate(files, 1):
        drawing(path, i)
    hashes = [hashlib.sha256(path.read_bytes()).digest() for path in files]
    options = dict(fullSheets=True, differencesOnly=True, exportFindingsCSV=True)
    (root / "Report.json").write_text(json.dumps(options), encoding="utf-8")
    result = subprocess.run([worker, *files], capture_output=True, check=True, timeout=100,
                            encoding="utf-8", env=dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(root)))
    report = Path(result.stdout.strip())
    assert hashes == [hashlib.sha256(path.read_bytes()).digest() for path in files]
    csv = report.with_name(report.stem + " - Findings.csv").read_text(encoding="utf-8-sig")
    assert len(csv.splitlines()) == 3 and "F01" in csv and "F02" in csv
    with pdf.PdfDocument(report) as doc:
        assert len(doc) == 5
        for index in (1, 2, 4):
            page = doc[index]
            paths = list(page.get_objects(filter=[pdf.raw.FPDF_PAGEOBJ_PATH]))
            assert len(paths) > 4000, (index, len(paths))
            assert "ROOM 80" in page.get_textpage().get_text_range()
        # Render only the hatch beside F01 at 30x. Count actual strokes,
        # including their white gaps, independent of PDF content extraction.
        page = doc[1]
        strip = page.render(scale=30, crop=(396, 382, 842-412, 595-384)).to_pil().convert("L")
        row = [strip.getpixel((x, strip.height // 2)) < 185 for x in range(strip.width)]
        count = sum(dark and not prev for prev, dark in zip(row, row[1:]))
        assert count == 18, count
    print("PASS: A0, 18 fine strokes at 30x, vector overlay, details, full sheets, IDs and originals")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        verify(Path(sys.argv[1]).resolve(strict=True), Path(tmp))
