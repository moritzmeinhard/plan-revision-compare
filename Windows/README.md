# Windows 11 x64 development

These instructions build the unsigned English 1.3.0 Preview. Use synthetic plans for testing.

## Build and verification

1. On a native x64 Windows build host, install Swift (6.2 or newer) and the x64
   Visual Studio C++ toolchain and Windows SDK. Do not install those developer
   tools on the eventual user's PC. Obtain an audited, pinned x64 PDFium build
   with its required redistribution notices; PDFium is loaded offline from the
   worker's own directory, never downloaded at runtime.
2. Use x64 Developer PowerShell to run `Build-Preview.ps1` with
   `-PdfiumDirectory`, `-SwiftRuntimeDirectory` and a new `-OutputDirectory`.
   Confirm all release dependencies (including PDFium's dependencies and Swift
   runtimes) are available on a clean Windows PC. Include their exact license
   notices before transferring any binaries.
3. Exercise the worker without registering Explorer:
   `PlanPortableWorker.exe "C:\…\Plan REV-1.pdf" "C:\…\Plan REV-2.pdf"`.
   On the development host the optional acceptance harness runs via
   `python Tests/Portable/smoke.py path/to/PlanPortableWorker.exe` after installing
   the fixture-only Python packages `pypdfium2`, `reportlab` and `Pillow`.
   The Windows worker does not need Python.
4. Only on a personally controlled test PC and with approval, register the
   **classic** context-menu candidate from a stable local installation folder
   using `Register-Preview.ps1`. Reversal is `-Unregister`; originals are not
   touched and default PDF app is unchanged. Do not bypass execution policy or
   corporate security controls. In Windows 11 the candidate is intended for
   “Show more options,” **not** the modern menu. The modern menu needs separate
   app identity/packaging/signing work. If recent Windows builds hide “Show more
   options,” enable it from “Customize menu.” For modern integration see [Microsoft Learn](https://learn.microsoft.com/en-us/windows/apps/desktop/modernize/integrate-packaged-app-with-file-explorer).
5. Separately run `Report-Settings.ps1` to configure the six independent report
   views, unchanged sheets and optional logo. It is not invoked during compare.
   Verify settings end to end on Windows before distribution.

## Behavior

- Exactly two local PDF paths in the same folder. Recognized comparable revision
  names (`REV-1` and `REV-2`) determine old/new; otherwise report labels A/B
  don't imply chronology. No settings prompt on compare.
- The Mac Swift engine for matching, alignment and visual regions is reused.
  PDFium replaces PDFKit. Ambiguous assignments and unsafe alignments remain
  exceptions rather than fabricated diffs. The Vision proposal adapter from
  macOS is not available; low-quality/skewed scans may fail to align.
- A complete report is created beside the sources, with a unique filename;
  neither source nor a previous report is overwritten. The output folder must
  be writable. Compare is offline.
- The portable renderer follows the macOS report layout. Supported vector sheets
  retain original ink through PDFium forms. Raster fallbacks still apply.
  Text outside WinAnsi may be substituted in report display, not paths.
- Finding numbers link between the marked plan and matching excerpt when both
  views are present. With only overview and excerpt pages, the excerpt links to
  the corresponding sheet row.
- The preview ZIP uses the unsigned x64 `PlanSetupEN.exe` to register the
  classic Explorer action for the current user. After extracting it to a stable
  local folder, use `Install.cmd`. Use `Uninstall.cmd` before moving or
  removing the package. Stop if Windows or device policy blocks the preview.

## Launch verification ZIP

The launch workflow builds and tests the native worker, then assembles the ZIP
with `Build-PreviewZip.ps1`. The native packager selects transitive imports with the Visual Studio
dependency inspector, includes just the two synthetic example PDFs, and copies
the notices from the exact PDFium archive. The Swift 6.2.3 Windows x64 runtime
installer does not contain separate license files. The package checks each
selected Swift DLL against the audited installer runtime, and fetches the
release-tagged Swift, Foundation, Dispatch and Foundation ICU licenses and
notices by SHA-256. The runtime hashes in `Swift-Runtime-Notices.json` come
from the `rtl.cab` in the official Swift 6.2.3 Windows x64 installer. The
cabinet's SHA-512 was checked against the installer's manifest. The accompanying ICU 74.1 license is from the Unicode
project. Missing files or mismatched digests stop ZIP creation.
The package uses Microsoft's official Visual C++ Redistributable (v14, x64)
as a system prerequisite. The ZIP does not redistribute Microsoft VC DLLs.
The user guide links to the official Microsoft download.

The runner tests the extracted package with the standard Windows PATH, loads
the Explorer DLL, checks per-user registration and removal, and reruns the PDF
suite. The workflow uploads the exact tested ZIP, its SHA-256 checksum and a synthetic
sample report with seven-day retention. Test Windows 11 Explorer multi-selection
separately on a desktop. Windows 10 compatibility remains unverified.
