"""Stage the pinned arm64 PDFium library and its accompanying notices for the Mac app."""
import hashlib
import os
from pathlib import Path
import sys
from urllib.request import urlopen
from zipfile import ZipFile

wheel = Path(".build/pdfium-5.13.0-arm64.whl")
source = "https://files.pythonhosted.org/packages/08/99/1fe58428b69d2722dcbcfaa08ce71834a332c5b518fd58874bcef936b823/pypdfium2-5.13.0-py3-none-macosx_13_0_arm64.whl"
digest = "da5c7b74eebf40b5c1fbe1de01aa1edc8827a79fb1efd999616bc20dcaf77ba4"
if not wheel.exists():
    with urlopen(source, timeout=60) as response:
        payload = response.read()
    if hashlib.sha256(payload).hexdigest() != digest:
        sys.exit("Unexpected PDFium wheel digest")
    pending = wheel.with_suffix(f".{os.getpid()}.tmp")
    pending.write_bytes(payload)
    pending.replace(wheel)
if hashlib.sha256(wheel.read_bytes()).hexdigest() != digest:
    sys.exit(f"Unexpected digest of {wheel}")
contents = Path(sys.argv[1])
with ZipFile(wheel) as archive:
    notices = "pypdfium2-5.13.0.dist-info/licenses/"
    for member in archive.namelist():
        if member.startswith(notices) and not member.endswith("/"):
            target = contents / "Resources" / "PDFium-Licenses" / member[len(notices):]
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(archive.read(member))
    frameworks = contents / "Frameworks"
    frameworks.mkdir(exist_ok=True)
    (frameworks / "libpdfium.dylib").write_bytes(archive.read("pypdfium2_raw/libpdfium.dylib"))
