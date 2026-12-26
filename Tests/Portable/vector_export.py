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


def drawing(path, revision, colored=False):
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
            if colored:
                if (i, j, revision) not in [(6, 8, 2), (12, 4, 1)]:
                    continue
                page.setLineWidth(1)
                for n in range(7):
                    page.arc(x + 10 + 20*n, y + 122, x + 30 + 20*n, y + 142, 0, 180)
                page.line(x + 10, y + 98, x + 54, y + 126)
                page.setFont("Helvetica", 10)
                page.drawString(x + 57, y + 110, "FD60   1.25 m")
            elif (i, j) in [(6, 8), (12, 4)]:
                page.setLineWidth(4)
                page.rect(x + 10, y + 100, 65 if revision == 1 else 115, 45)
    page.setFont("Helvetica", 18)
    page.drawString(3000, 40, "Sheet A-101")
    page.save()


def verify(worker, root, colored=False):
    files = [root / f"A0 REV-{i}.pdf" for i in (1, 2)]
    for i, path in enumerate(files, 1):
        drawing(path, i, colored)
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
        if colored:
            assert "Added" in csv and "Removed" in csv
            for index in (1, 3):  # Overlay and Differences Only
                for x, y, added in [(395, 392, True), (590, 262, False)]:
                    # At 35x the diagonal moves about 0.64 screen pixels per column.
                    # The old analysis bitmap stayed level for ~10 pixels at a time.
                    image = doc[index].render(scale=35, crop=(x, y, 842-x-31, 595-y-13)).to_pil().convert("RGB")
                    def colored_pixel(col, row):
                        r, g, b = image.getpixel((col, row))
                        return g - r > 75 if added else r - g > 100
                    centers = []
                    for col in range(110, 310):
                        rows = [r for r in range(145, 390) if colored_pixel(col, r)]
                        assert rows, (index, added, col)
                        centers.append(sum(rows) / len(rows))
                    offsets = [y + x * 28 / 44 for x, y in enumerate(centers)]
                    assert max(offsets) - min(offsets) < 2, (index, added, max(offsets) - min(offsets))
                    # Seven scallops have seven separate tops at a common height.
                    peaks = max(sum(b and not a for a, b in zip(row, row[1:]))
                                for row in ([colored_pixel(c, r) for c in range(20, 1050)]
                                            for r in range(10, 140, 3)))
                    assert peaks >= 7, peaks
            print("PASS: A0 added and removed vector curves and diagonals at 35x in both maps")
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
        worker = Path(sys.argv[1]).resolve(strict=True)
        verify(worker, Path(tmp))
        verify(worker, Path(tmp), colored=True)
