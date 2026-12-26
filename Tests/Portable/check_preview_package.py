"""Verify the extracted Windows preview, registration and example export."""
import ctypes
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from time import monotonic
from uuid import UUID
import winreg

from smoke import regular_pdf_digest

payload = Path(sys.argv[1]).resolve(strict=True)
manifest = payload / "SHA256SUMS.txt"
expected = {name: digest for digest, name in
            (line.split("  ", 1) for line in manifest.read_text(encoding="utf-8").splitlines())}
actual = {p.relative_to(payload).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
          for p in payload.rglob("*") if p.is_file() and p != manifest}
assert expected == actual, "Package inventory mismatch"
print(f"Verified all {len(actual)} extracted file digests.", flush=True)
library = ctypes.WinDLL(str(payload / "PlanExplorerEN.dll"), winmode=0x100 | 0x800)
assert library.DllCanUnloadNow() == 0
for name in ("Install.cmd", "Uninstall.cmd", "Start Here.txt", "Report-Settings.ps1"):
    assert (payload / name).is_file(), name
for name in ("LICENSE", "PDFium-8193/LICENSE", "Swift-6.2.3"):
    assert (payload / "Licenses" / name).exists(), name
examples = payload / "Examples"
pair = sorted(examples.iterdir())
assert {path.name for path in pair} == {"Sample Plan REV-1.pdf", "Sample Plan REV-2.PDF"}
assert set(path for path in payload.rglob("*") if path.suffix.lower() == ".pdf") == set(pair)

windows = Path(os.environ["SystemRoot"])
standard_env = dict(os.environ, PATH=os.pathsep.join(map(str, (windows / "System32", windows))))
class_id = "{FDC1218D-3491-4BAA-862D-48683D2869F3}"
server_key = rf"Software\Classes\CLSID\{class_id}"
menu_key = r"Software\Classes\SystemFileAssociations\.pdf\shell\PlanRevisionCompareEN"


def verify_class_factory():
    guid_type = ctypes.c_ubyte * 16
    clsid = guid_type.from_buffer_copy(UUID(class_id).bytes_le)
    iid = guid_type.from_buffer_copy(UUID("00000001-0000-0000-C000-000000000046").bytes_le)
    factory = ctypes.c_void_p()
    get_class_object = library.DllGetClassObject
    get_class_object.argtypes = [ctypes.POINTER(guid_type), ctypes.POINTER(guid_type),
                                 ctypes.POINTER(ctypes.c_void_p)]
    get_class_object.restype = ctypes.c_long
    assert get_class_object(ctypes.byref(clsid), ctypes.byref(iid), ctypes.byref(factory)) == 0
    assert factory.value
    vtable = ctypes.cast(factory, ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p))).contents
    release = ctypes.WINFUNCTYPE(ctypes.c_ulong, ctypes.c_void_p)(vtable[2])
    assert release(factory) == 0
    assert library.DllCanUnloadNow() == 0


def registry_value(key, name):
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key) as handle:
            if name is None:
                return True
            return winreg.QueryValueEx(handle, name)[0]
    except FileNotFoundError:
        return None


def setup(command, expected=True):
    process = subprocess.run([str(payload / "PlanSetupEN.exe"), command], cwd=payload, env=standard_env,
                             capture_output=True, timeout=30)
    assert (process.returncode == 0) == expected, process
    return process


folder_key = r"Software\Classes\Directory\shell\PlanRevisionCompareEN"
assert not registry_value(folder_key, None)
assert not registry_value(server_key, None) and not registry_value(menu_key, None), "Use a fresh Windows test account"
verify_class_factory()
# A partially extracted copy must not leave a broken command in Explorer.
with tempfile.TemporaryDirectory() as partial:
    missing = "FoundationEssentials.dll"
    for path in payload.iterdir():
        if path.is_file() and path.name != missing:
            shutil.copyfile(path, Path(partial) / path.name)
    process = subprocess.run([str(Path(partial) / "PlanSetupEN.exe"), "install"], cwd=partial,
                             env=standard_env, capture_output=True, timeout=30)
    assert process.returncode != 0 and b"Incomplete package" in process.stderr, process
    assert all(not registry_value(key, None) for key in (server_key, menu_key, folder_key))
started = monotonic()
print("Checking per-user registration and removal.", flush=True)
try:
    assert b"Explorer command registered." in setup("install").stdout
    assert b"Run Uninstall.cmd before updating." in setup("install", expected=False).stderr
    assert registry_value(folder_key, "ExplorerCommandHandler") == class_id
    assert registry_value(folder_key, "MultiSelectModel") == "Player"
    assert registry_value(menu_key, "") == "Compare Plan Revisions"
    assert registry_value(menu_key, "OwnerTag") == "PlanRevisionCompare EN Preview"
    assert registry_value(server_key, "OwnerTag") == "PlanRevisionCompare EN Preview"
    assert registry_value(menu_key, "ExplorerCommandHandler") == class_id
    assert registry_value(menu_key, "MultiSelectModel") == "Player"
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, server_key + r"\InprocServer32") as key:
        assert Path(winreg.QueryValueEx(key, "")[0]).samefile(payload / "PlanExplorerEN.dll")
finally:
    removed = setup("uninstall")
assert b"Explorer command removed." in removed.stdout
assert not registry_value(folder_key, None)
assert not registry_value(server_key, None) and not registry_value(menu_key, None)
setup("uninstall")
try:
    setup("install")
    assert registry_value(menu_key, "ExplorerCommandHandler") == class_id
finally:
    setup("uninstall")
assert all(not registry_value(key, None) for key in (server_key, menu_key, folder_key))
print(f"Per-user setup and removal verified in {monotonic() - started:.1f} seconds.", flush=True)

with tempfile.TemporaryDirectory(prefix="Plan Comparison Package-") as work:
    folder = Path(work)
    inputs = [folder / source.name for source in pair]
    for source, target in zip(pair, inputs):
        shutil.copyfile(source, target)
    env = dict(standard_env, PLAN_COMPARE_EN_SETTINGS_DIRECTORY=str(folder / "isolated-settings"))
    launched = monotonic()
    print("Launching the exact worker with Explorer arguments and standard Windows PATH.", flush=True)
    result = subprocess.run(
        [str(payload / "PlanPortableWorker.exe"), "--explorer", *map(str, inputs)],
        cwd=payload, env=env, encoding="utf-8", capture_output=True, timeout=100, check=True,
    )
    print(f"Packaged worker returned in {monotonic() - launched:.1f} seconds.", flush=True)
    report = folder / "Plan Comparison.pdf"
    assert Path(result.stdout.strip()).samefile(report)
    regular_pdf_digest(report)
    assert all(regular_pdf_digest(a) == regular_pdf_digest(b) for a, b in zip(pair, inputs))
    if len(sys.argv) > 2:
        shutil.copyfile(report, Path(sys.argv[2]))

print("PASS: per-user install/removal, Explorer DLL loading, and the clean-PATH worker on the shipped examples.")
