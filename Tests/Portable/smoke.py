"""Portable worker acceptance: report content and publication, not Explorer."""
import concurrent.futures, ctypes, hashlib, json, os, pathlib, re, shutil, stat, subprocess, sys, tempfile
from contextlib import closing
import pypdfium2 as pdfium
from PIL import Image

def regular_pdf_digest(path):
    info = path.lstat()
    assert stat.S_ISREG(info.st_mode) and not path.is_symlink(), ("Report is not a regular file", path)
    assert not getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT, (
        "Report is a Windows reparse point", path,
    )
    with path.open("rb") as stream:
        assert stream.read(5) == b"%PDF-", ("Missing PDF header", path)
        stream.seek(0)
        return hashlib.file_digest(stream, "sha256").hexdigest()

def report_links(path):
    raw = pdfium.raw
    result = []
    with pdfium.PdfDocument(path) as doc:
        for index in range(len(doc)):
            with closing(doc[index]) as page, closing(page.get_textpage()) as text:
                cursor = ctypes.c_int()
                link = raw.FPDF_LINK()
                while raw.FPDFLink_Enumerate(page.raw, ctypes.byref(cursor), ctypes.byref(link)):
                    box = raw.FS_RECTF()
                    assert raw.FPDFLink_GetAnnotRect(link, ctypes.byref(box))
                    label = text.get_text_bounded(box.left, box.bottom, box.right, box.top).strip()
                    action = raw.FPDFLink_GetAction(link)
                    assert action and raw.FPDFAction_GetType(action) == raw.PDFACTION_GOTO
                    dest = raw.FPDFAction_GetDest(doc.raw, action)
                    assert dest
                    target = raw.FPDFDest_GetDestPageIndex(doc.raw, dest)
                    assert 0 <= target < len(doc)
                    has_x, has_y, has_zoom = (ctypes.c_int() for _ in range(3))
                    x, y, zoom = (ctypes.c_float() for _ in range(3))
                    assert raw.FPDFDest_GetLocationInPage(dest, *(ctypes.byref(v) for v in (has_x, has_y, has_zoom, x, y, zoom)))
                    assert has_x.value and has_y.value and not has_zoom.value
                    result.append((label, index, target, x.value, y.value))
    return result


def finding_links(path):
    result = []
    with pdfium.PdfDocument(path) as doc:
        for label, source, target, x, y in report_links(path):
            if not re.fullmatch(r"F[0-9]+", label):
                continue
            with closing(doc[target]) as page, closing(page.get_textpage()) as text:
                if "Overview" in text.get_text_range().splitlines()[0]:
                    assert "A-101 (p. 1)" in text.get_text_bounded(x, y - 45, 326, y)
                else:
                    # Each destination must resolve to the matching marker or row.
                    nearby = text.get_text_bounded(x - 2, y - 60, x + 120, y + 1)
                    assert re.findall(r"F[0-9]+", nearby) == [label], (label, nearby, target, x, y)
            result.append((label, source, target, x, y))
    return result


def assert_finding_round_trips(path, plan, excerpt):
    links = finding_links(path)
    assert sorted(link[:3] for link in links) == sorted(
        (code, src, dst) for code in ("F01", "F02")
        for src, dst in ((plan, excerpt), (excerpt, plan))
    ), links
    # Links landing on one excerpt page must use two different row heights.
    assert len({y for _, _, dst, _, y in links if dst == excerpt}) == 2, links


def verify(root, binary):
    base = root / "Plans – α"
    settings = root / "Report Settings"
    settings.mkdir()
    subprocess.run([sys.executable, str(pathlib.Path(__file__).with_name("fixtures.py")), str(base)], check=True)
    env = dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(settings))
    if os.name == "nt":
        # Run the packaged worker without developer or Swift directories on PATH.
        windows = pathlib.Path(os.environ["SystemRoot"])
        env["PATH"] = os.pathsep.join(map(str, (windows / "System32", windows)))
    reports = {}
    old = base / "Sample Plan REV-1.pdf"
    new = base / "Sample Plan REV-2.PDF"
    scan_old = base / "Scan REV-1.pdf"
    scan_new = base / "Scan REV-2.pdf"
    set_old = base / "Drawing Set REV-1.pdf"
    set_new = base / "Drawing Set REV-2.pdf"
    bulk_old = base / "Long Set REV-1.pdf"
    bulk_new = base / "Long Set REV-2.pdf"
    sources = (old, new, scan_old, scan_new, set_old, set_new, bulk_old, bulk_new)
    digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    before = [digest(p) for p in sources]
    def call(*args, expected=True):
        job = subprocess.run([str(binary), *map(str,args)], cwd=root, env=env,
                             capture_output=True, timeout=100, encoding="utf-8")
        assert (job.returncode == 0) == expected, (args, job)
        if expected:
            # Explorer does not consume stdout. Check the named PDF directly beside
            # the fixture inputs, then verify the reported path resolves to that file.
            file = pathlib.Path(job.stdout.strip())
            assert file.is_absolute() and re.fullmatch(r"Plan Comparison(?: [0-9]+)?\.pdf", file.name), job.stdout
            actual = base / file.name
            assert actual.is_file(), (
                "Report missing beside inputs", ascii(str(actual)), ascii(job.stdout),
                [ascii(p.name) for p in base.iterdir()],
            )
            assert file.is_file() and file.samefile(actual), (
                "Reported path does not resolve to the PDF beside the inputs",
                ascii(str(actual)), ascii(job.stdout),
            )
            assert actual not in reports, ("Existing report reused", actual)
            return actual, regular_pdf_digest(actual)
        return job.stderr

    def record(export):
        path, checksum = export
        assert path not in reports, ("Existing report reused", path)
        reports[path] = checksum
        return path

    def inspect(path):
        with pdfium.PdfDocument(path) as doc:
            pages = []
            for index in range(len(doc)):
                with closing(doc[index]) as page, closing(page.get_textpage()) as text:
                    pages.append(text.get_text_range())
            return pages

    collision = base / "Plan Comparison.pdf"
    collision.write_bytes(b"Already exists")
    report = record(call(new,old))
    assert collision.read_bytes() == b"Already exists"
    assert report.name == "Plan Comparison 2.pdf"
    txt = inspect(report)
    assert len(txt) == 3, txt
    assert "Overview" in txt[0] and "Before" in txt[0] and "After" in txt[0], txt
    assert all(header in txt[0] for header in ("Sheet", "Comparison", "Findings", "Report")), txt
    assert "A-101 (p. 1)" in txt[0] and "A-101 (p. 2)" in txt[0], txt
    assert "B-201 (p. 2)" in txt[0] and "B-201 (p. 1)" in txt[0], txt
    assert "No visible differences" in txt[0] and "2 findings" in txt[0], txt
    assert all(label in txt[1] for label in ("Overlay", "Source Files", "Unchanged")), txt
    assert "Detail Views" in txt[2] and all(label in txt[2] for label in ("Before:", "After:")), txt
    assert all(f"Page {number} / 3" in page for number, page in enumerate(txt, 1)), txt
    with pdfium.PdfDocument(report) as doc:
        assert doc.get_metadata_dict()["Title"] == "Plan Comparison"
        for page in doc:
            assert page.get_size() == (842, 595)
    assert_finding_round_trips(report, plan=1, excerpt=2)
    navigation = [(label, src, dst) for label, src, dst, _, _ in report_links(report)
                  if not re.fullmatch(r"F[0-9]+", label)]
    assert len(navigation) == 3, navigation
    assert any("p. 2" in label and (src, dst) == (0, 1) for label, src, dst in navigation), navigation
    assert {(src, dst) for label, src, dst in navigation if "‹ Overview" in label} == {(1, 0), (2, 0)}

    Image.new("RGB",(96,32),(25,75,125)).save(settings/"Report Logo.jpg", "JPEG")
    branded = record(call(old,new))
    with pdfium.PdfDocument(branded) as doc:
        raw = pdfium.raw
        for page in doc:
            sizes = []
            for obj in page.get_objects(filter=[raw.FPDF_PAGEOBJ_IMAGE]):
                width, height = ctypes.c_uint(), ctypes.c_uint()
                assert raw.FPDFImageObj_GetImagePixelSize(obj.raw, ctypes.byref(width), ctypes.byref(height))
                sizes.append((width.value, height.value))
            assert sizes.count((96, 32)) == 1, sizes
    (settings/"Report Logo.jpg").unlink()
    report2 = record(call(scan_old,scan_new))
    txt = inspect(report2)
    assert "Verify scan against original" in txt[0] and "possible finding" in txt[0], txt

    opts = dict(overview=False, overlay=False, excerpts=True, differencesOnly=True,
                fullSheets=False, exceptionSheets=False, includeUnchanged=False)
    def export_options(**changes):
        (settings / "Report.json").write_text(json.dumps(opts | changes), encoding="utf-8")
        return record(call(old, new))
    diff = export_options()
    assert "Detail Views" in inspect(diff)[0] and "Differences Only" in inspect(diff)[1]
    assert_finding_round_trips(diff, plan=1, excerpt=0)
    full = export_options(differencesOnly=False, fullSheets=True)
    assert "Full Sheets" in inspect(full)[1]
    assert_finding_round_trips(full, plan=1, excerpt=0)
    overview = export_options(differencesOnly=False, overview=True)
    assert sorted(link[:3] for link in finding_links(overview)) == [("F01", 1, 0), ("F02", 1, 0)]
    only_details = export_options(differencesOnly=False)
    assert len(inspect(only_details)) == 1 and report_links(only_details) == []
    only_overlay = export_options(differencesOnly=False, overlay=True, excerpts=False)
    assert len(inspect(only_overlay)) == 1 and report_links(only_overlay) == []
    unchanged = export_options(differencesOnly=False, overlay=True, includeUnchanged=True)
    assert len(inspect(unchanged)) == 3 and "B-201" in inspect(unchanged)[2]
    all_views = export_options(overview=True, overlay=True, fullSheets=True)
    txt = inspect(all_views)
    assert len(txt) == 5, txt
    assert all(title in page for title, page in zip(
        ("Overview", "Overlay", "Detail Views", "Differences Only", "Full Sheets"), txt)), txt
    assert sorted(link[:3] for link in finding_links(all_views)) == sorted(
        (code, src, dst) for code in ("F01", "F02") for src, dst in ((1, 2), (3, 2), (2, 1))
    )

    txt = inspect(export_options(differencesOnly=False, fullSheets=True, excerpts=False))
    assert len(txt) == 1 and "Full Sheets" in txt[0], txt
    (settings / "Report.json").write_text(
        json.dumps(opts | dict(differencesOnly=False, excerpts=False)), encoding="utf-8"
    )
    assert "at least one report view" in call(old,new,expected=False)

    (settings / "Report.json").unlink()
    many = record(call(set_old, set_new))
    txt = inspect(many)
    assert len(txt) == 7, txt
    assert "Sheets 1–14 of 17" in txt[0] and "Sheets 15–17 of 17" in txt[1], txt[:2]
    assert "F01–F05" in txt[0] and "B-201" in txt[0] and "Removed" in txt[0], txt[0]
    assert "Overlay" in txt[2] and all("Detail Views" in page for page in txt[3:6]), txt
    assert "Removed" in txt[6] and "B-201" in txt[6], txt[6]
    routes = [(label, src, dst) for label, src, dst, _, _ in report_links(many)]
    for code, excerpt in zip(("F01", "F02", "F03", "F04", "F05"), (3, 3, 4, 4, 5)):
        assert (code, 2, excerpt) in routes and (code, excerpt, 2) in routes, routes
    assert any("A-101" in label and (src, dst) == (0, 2) for label, src, dst in routes), routes
    assert any("B-201" in label and (src, dst) == (0, 6) for label, src, dst in routes), routes

    (settings / "Report.json").write_text(json.dumps({"includeUnchanged": True}), encoding="utf-8")
    bulk = record(call(bulk_old, bulk_new))
    with pdfium.PdfDocument(bulk) as doc:
        assert len(doc) == 251
        with closing(doc[250]) as page, closing(page.get_textpage()) as text:
            assert "Page 251 / 251" in text.get_text_range()
    (settings / "Report.json").unlink()

    second_folder = root / "other"; second_folder.mkdir()
    foreign = second_folder / new.name; shutil.copy(new,foreign)
    assert "the same folder" in call(old,foreign,expected=False)
    assert "exactly two" in call(old,expected=False)
    assert "different" in call(old,old,expected=False)
    assert "Could not open" in call(old,base/"Invalid PDF.pdf",expected=False)
    identical = base / "Copy.pdf"; shutil.copy(old,identical)
    txt = inspect(record(call(old,identical)))
    assert "File A" in txt[0] and "No visible differences" in txt[0]
    assert not list(base.glob(".Plan Comparison-*.tmp"))
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        a, b = map(record, pool.map(lambda _: call(old, new), range(2)))
        assert a != b and len(inspect(a)) == len(inspect(b)) == 3
        assert digest(a) == digest(b), "Identical settings and inputs produced different PDF bytes"
    assert collision.read_bytes() == b"Already exists"
    assert all(regular_pdf_digest(path) == checksum for path, checksum in reports.items()), "An earlier report changed"
    assert before == [digest(p) for p in sources]
    assert not list(base.glob(".Plan Comparison-*.tmp"))
    print(f"PASS: {len(reports)} readable regular PDFs, Unicode paths, collision, concurrent export, "
          "unchanged inputs and reports, A4 layout, overview and excerpt pagination, finding links, "
          "reorder, scan, logo, settings, invalid input.")

if __name__ == "__main__":
    binary = pathlib.Path(sys.argv[1]).resolve(strict=True)
    from ignore_text import check as verify_ignore_text
    from findings_csv import check as verify_findings_csv
    from native_text_readout import verify as verify_text_readout
    from branding import verify as verify_branding

    with tempfile.TemporaryDirectory(prefix="plan-compare-smoke-") as path:
        verify(pathlib.Path(path), binary)
        verify_ignore_text(binary, pathlib.Path(path) / "ignore-text")
        verify_findings_csv(binary, pathlib.Path(path) / "findings-csv")
        verify_text_readout(binary, pathlib.Path(path) / "native-text-readout")
        verify_branding(binary, pathlib.Path(path) / "branding")
