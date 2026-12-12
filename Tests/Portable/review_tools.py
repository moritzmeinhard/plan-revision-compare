"""End-to-end review tools. All documents and settings live in the test directory."""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import pypdfium2 as pdfium
from reportlab.pdfgen.canvas import Canvas
from revision_review import check_report


def drawing(path, rev, mixed=False):
    pdf = Canvas(str(path), pagesize=(840, 594), invariant=1)
    pdf.rect(40, 120, 480, 400)
    for x in range(80, 460, 45):
        pdf.rect(x, 180, 34, 230)
    pdf.rect(575, 20, 230, 160)
    pdf.setFont("Helvetica", 10)
    pdf.drawString(590, 150, "Sheet A-101")
    pdf.drawString(590, 120, f"Revision 0{rev}")
    pdf.drawString(590, 90, f"Issue Date 2026-01-0{rev}")
    pdf.drawString(590, 60, "Scale 1:50")
    pdf.drawString(80, 48, "900" if rev == 1 else "950")
    pdf.drawString(600, 350, "FD30" if rev == 1 else "FD60")
    if rev == 2:
        pdf.line(548, 42, 548, 83)
        if mixed:
            pdf.rect(639, 122, 1, 2, fill=1)
    pdf.save()


def run(paths, settings, success=True):
    env = dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(settings))
    result = subprocess.run([worker, *paths], capture_output=True, timeout=100, env=env, encoding="utf-8")
    assert (result.returncode == 0) == success, result
    return Path(result.stdout.strip()) if success else result.stderr


def pages(path):
    with pdfium.PdfDocument(path) as doc:
        return [page.get_textpage().get_text_range() for page in doc]


def verify(root):
    settings = root / "settings"
    settings.mkdir()
    sources = [root / f"Drawing REV-{rev}.pdf" for rev in (1, 2)]
    for mixed in (False, True):
        for rev, source in enumerate(sources, 1):
            drawing(source, rev, mixed)
        report = run(sources, settings)
        content = pages(report)
        assert check_report(report) == 5, content
        assert "Title Block" in content[-1] and "Issue Date" in content[-1], content
        assert ("Revision 01" in content[-1]) == (not mixed), content
        assert all("Title Block" not in page for page in content[:-1])
        assert "900" in "".join(content[:-1]) and "FD30" in "".join(content[:-1])
    print("Title block, mixed geometry, dimension, legend and backlinks passed")
    left, right = root / "Set A", root / "Set B"
    left.mkdir()
    right.mkdir()
    assert "at least one PDF" in run([left, right], settings, False)
    assert "two folders" in run([left, sources[1]], settings, False)
    for folder, rev in [(left, 1), (right, 2)]:
        drawing(folder / "A-101.pdf", rev)
        drawing(folder / f"Ambiguous REV-{rev}.pdf", rev)
        drawing(folder / f"Unmatched {rev}.pdf", rev)
        (folder / "nested").mkdir()
        drawing(folder / "nested" / "Nested.pdf", rev)
    drawing(left / "Ambiguous REV-3.pdf", 1)
    first = run([right, left], settings)
    initial = first.read_bytes()
    second = run([left, right], settings)
    assert first != second and first.read_bytes() == initial == second.read_bytes()
    html = first.read_text(encoding="utf-8")
    assert all(value in html for value in ["Only in A", "Only in B", "Ambiguous file names"])
    assert "Nested" not in html and html.count("href=") == 1
    from urllib.parse import unquote
    paired = first.parent / unquote(html.split('href="')[1].split('"')[0])
    assert "File A" in pages(paired)[0] and check_report(paired) == 5
    print("Folder index and neutral labels passed")
    assert not list(root.glob("*Markups*"))
    (settings / "Report.json").write_text(json.dumps({"exportMarkupCopy": True, "exportFindingsCSV": True}))
    before = [hashlib.sha256(path.read_bytes()).digest() for path in sources]
    report = run(sources, settings)
    marked = root / (report.stem + " - After Markups.pdf")
    assert marked.exists(), list(root.iterdir())
    assert (root / (report.stem + " - Findings.csv")).is_file()
    raw = pdfium.raw
    identifiers = set()
    with pdfium.PdfDocument(marked) as document:
        page = document[0]
        for index in range(raw.FPDFPage_GetAnnotCount(page.raw)):
            annotation = raw.FPDFPage_GetAnnot(page.raw, index)
            try:
                assert raw.FPDFAnnot_GetSubtype(annotation) == raw.FPDF_ANNOT_SQUARE
                label = (ctypes.c_ushort * 100)()
                size = raw.FPDFAnnot_GetStringValue(annotation, b"Contents", label, ctypes.sizeof(label))
                message = bytes(label)[:size-2].decode("utf-16-le")
                identifiers.add(message.split()[0])
                rect = raw.FS_RECTF()
                assert raw.FPDFAnnot_GetRect(annotation, ctypes.byref(rect))
                colors = [ctypes.c_uint() for _ in range(4)]
                assert raw.FPDFAnnot_GetColor(annotation, 0, *[ctypes.byref(c) for c in colors])
                expected = {"Removed": (239,36,0), "Added": (46,180,1), "Changed": (255,217,0)}
                assert tuple(c.value for c in colors[:3]) == expected[message.split()[-1]]
                if message.startswith("F04 "):
                    assert rect.left < 548 < rect.right and rect.bottom < 60 < rect.top, rect
            finally:
                raw.FPDFPage_CloseAnnot(annotation)
    assert identifiers == {"F01", "F02", "F03", "F04", "F05"}, identifiers
    assert before == [hashlib.sha256(path.read_bytes()).digest() for path in sources]
    print("Markup coordinates, colors, IDs, CSV and source integrity passed")


if __name__ == "__main__":
    worker = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory() as directory:
        verify(Path(directory))
