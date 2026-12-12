"""End-to-end review tools. All documents and settings live in the test directory."""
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


if __name__ == "__main__":
    worker = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory() as directory:
        verify(Path(directory))
