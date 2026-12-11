"""Check the real worker's opt-in findings CSV, including safe collision handling."""
import csv
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from revision_review import plan


def check(worker, root):
    root.mkdir(parents=True, exist_ok=False)
    settings = root / "settings"
    settings.mkdir()
    inputs = [root / f"Drawing REV-{version}.pdf" for version in (1, 2)]
    for version, path in enumerate(inputs, 1):
        plan(path, version, "mixed")
    expected = [hashlib.sha256(path.read_bytes()).digest() for path in inputs]

    def run(files=inputs):
        invocation = subprocess.run([worker, *files], capture_output=True, check=True, text=True, timeout=100,
                                    env=dict(os.environ, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(settings)))
        pdf = Path(invocation.stdout.strip())
        assert pdf.is_file(), invocation.stdout
        return pdf

    report = run()
    assert report.name == "Plan Comparison.pdf"
    assert not list(root.glob("*.csv"))
    collision = root / "Plan Comparison 2 - Findings.csv"
    collision.write_text("original user content", encoding="utf-8")
    (settings / "Report.json").write_text(json.dumps({
        "exportFindingsCSV": True, "overlay": False, "excerpts": False
    }), encoding="utf-8")
    assert run().name == "Plan Comparison 2.pdf"
    sidecar = root / "Plan Comparison 2 - Findings 2.csv"
    assert collision.read_text(encoding="utf-8") == "original user content"
    assert sidecar.read_bytes().startswith(b"\xef\xbb\xbf")
    with sidecar.open(newline="", encoding="utf-8-sig") as file:
        header, *rows = csv.reader(file)
    assert header == ["Sheet", "Finding", "Change type", "Status", "Comment"]
    assert {row[1] for row in rows} == {f"F{i:02}" for i in range(1, 6)}, rows
    assert len(rows) == 5 and all("A-101" in row[0] for row in rows), rows
    assert all(row[2] and set(row[2].split("; ")) <= {"Added", "Removed", "Changed"} for row in rows), rows
    assert all(row[3:] == ["", ""] for row in rows)
    assert expected == [hashlib.sha256(path.read_bytes()).digest() for path in inputs]

    identical = root / "Drawing REV-3.pdf"
    shutil.copyfile(inputs[0], identical)
    assert run([inputs[0], identical]).name == "Plan Comparison 3.pdf"
    with (root / "Plan Comparison 3 - Findings.csv").open(newline="", encoding="utf-8-sig") as file:
        assert list(csv.reader(file)) == [header]
    assert not list(root.glob(".Plan Findings-*.tmp"))
    print("PASS: optional findings CSV, five actual finding IDs and categories, UTF-8 BOM, untouched collision, and header-only report")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="plan-compare-csv-") as directory:
        check(Path(sys.argv[1]).resolve(strict=True), Path(directory) / "comparison")
