"""Check opt-in branding and preserve visible page numbers and PDF destinations."""
import ctypes
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import pypdfium2 as pdfium

from revision_review import plan


def report_links(document):
    raw = pdfium.raw
    result = []
    for index in range(len(document)):
        page = document[index]
        cursor, link = ctypes.c_int(), raw.FPDF_LINK()
        while raw.FPDFLink_Enumerate(page.raw, ctypes.byref(cursor), ctypes.byref(link)):
            target = raw.FPDFLink_GetDest(document.raw, link)
            if not target:
                action = raw.FPDFLink_GetAction(link)
                assert action and raw.FPDFAction_GetType(action) == raw.PDFACTION_GOTO
                target = raw.FPDFAction_GetDest(document.raw, action)
            assert target
            page_index = raw.FPDFDest_GetDestPageIndex(document.raw, target)
            assert 0 <= page_index < len(document)
            box = raw.FS_RECTF()
            assert raw.FPDFLink_GetAnnotRect(link, ctypes.byref(box))
            flags = [ctypes.c_int() for _ in range(3)]
            coords = [ctypes.c_float() for _ in range(3)]
            assert raw.FPDFDest_GetLocationInPage(target, *(ctypes.byref(v) for v in flags + coords))
            result.append((index, page_index, box.left, box.bottom, box.right, box.top,
                           *(v.value for v in flags + coords)))
    assert result
    return result


def verify(worker, folder):
    settings = folder / "settings"
    settings.mkdir(parents=True)
    a, b = [folder / f"Branding REV-{n}.pdf" for n in (1, 2)]
    plan(a, 1, "mixed")
    plan(b, 2, "mixed")
    before = [a.read_bytes(), b.read_bytes()]

    def export(options):
        (settings / "Report.json").write_text(json.dumps(options), encoding="utf-8")
        env = dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(settings))
        output = subprocess.run([worker, a, b], env=env, capture_output=True,
                                encoding="utf-8", timeout=100, check=True).stdout.strip()
        with pdfium.PdfDocument(output) as doc:
            return [page.get_textpage().get_text_range() for page in doc], report_links(doc)

    defaults, original_links = export({})
    blank, blank_links = export({"companyName": "  ", "reportFooterText": "\n\t"})
    assert blank == defaults and blank_links == original_links
    branded, links = export({"companyName": "Müller\n und Partner ",
                             "reportFooterText": " Internal review only.\t"})
    assert len(branded) == len(defaults) and links == original_links and len(branded) > 1
    for i, page in enumerate(branded, 1):
        assert "Müller und Partner" in page and "Internal review only." in page, page
        assert f"Page {i} / {len(branded)}" in page, page
    assert [a.read_bytes(), b.read_bytes()] == before
    print(f"PASS: optional branding on {len(branded)} PDF pages, identical blank output and links")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="plan-compare-branding-") as directory:
        verify(Path(sys.argv[1]).resolve(strict=True), Path(directory))
