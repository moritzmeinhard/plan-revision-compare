# Development

- `Sources/PlanEngine/` contains sheet matching, alignment and change detection in Swift.
- `Sources/PlanCore/` contains PDF import, comparison and reporting. macOS uses PDFKit, Core Graphics and Vision. The portable renderer uses PDFium.
- `Sources/PlanWorker/` and `Sources/PlanSettings/` contain the macOS Finder worker and SwiftUI settings.
- `Sources/PlanPortableWorker/` and `Windows/` contain the portable worker, Explorer command, installer and Windows settings.
- `Tests/` contains XCTest cases, synthetic fixtures and end-to-end Windows checks.

## Text separation

Sheet pairing uses the original pages. Both workers use PDFium to render geometry on a temporary page handle, deactivating actual text objects. They keep separate path objects at every position. The supported subset contains paths and ordinary opaque black fill text with a readable backing font. Transformed text can qualify. Images, forms, annotations, effective clipping, transparency, knockout text and unsupported objects trigger a full comparison for the pair. A page without separable text also triggers full comparison. Alignment uses the original page evidence where the geometry images differ. The app writes no edited source PDF.

## macOS

```sh
swift test -c release
./Scripts/package.sh
```

The Mac build stages the Apple Silicon PDFium library from the SHA-256-pinned pypdfium2 5.13.0 wheel and copies its bundled license notices into the app. Python 3 and a network connection are needed for the first build, or place the pinned wheel at `.build/pdfium-5.13.0-arm64.whl` for an offline build. Both runtime modes work offline. `swift build` alone builds the command line tools. To exercise geometry review with the bundled dependency use the worker inside the staged app.

The package script builds and ad-hoc signs the app, generates the synthetic PDFs in `Examples`, and writes the Apple Silicon ZIP and `SHA256SUMS-macOS.txt` under `dist/`. For a worker smoke test without installing the Quick Action, run these commands from the checkout.

```sh
work="$(mktemp -d)"
swift Scripts/smoke-fixtures.swift "$work/Examples"
PLAN_COMPARE_EN_SETTINGS_DIRECTORY="$work/Settings" \
  "dist/Plan Revision Compare EN.app/Contents/Helpers/PlanWorker" \
  "$work/Examples/Sample Plan REV-1.pdf" "$work/Examples/Sample Plan REV-2.pdf"
```

Open the resulting PDF and check the report text, metadata and finding links. Test the Finder menu separately with synthetic plans and confirm the input file checksums stay the same.

## Revision-field regression

Run `python Tests/Portable/revision_review.py /path/to/worker` with the Python test dependencies from the Windows workflow. It accepts either worker. Add `--output new-directory` to keep the six synthetic comparisons and their PDFs.

The control pair contains one native text object changing from `Revision 01` to `Revision 02`. A second pair also changes a separate vector mark inside the last digit's bounds. Both pairs have matching digit coordinates across revisions, one changed region, and all changed pixels inside the digit box. Removing just the two revision text objects in memory and rendering again leaves a difference only in the second pair. Text and bounds alone would classify both pairs alike.

The default comparison keeps both revision findings on the primary map. To exercise the opt-in geometry review with the same PDF test dependencies, run `python Tests/Portable/ignore_text.py /path/to/worker new-output-directory`. The test generates off/on reports for each pair and verifies notices, findings, links, input hashes and saved settings.

## Windows build

Use native x64 Developer PowerShell for Visual Studio 2022, Swift 6.2.3 and the x64 PDFium build pinned in the workflow. See [Windows build instructions](../Windows/README.md).

The [launch verification workflow](../.github/workflows/windows-preview.yml) runs on pushes to `main` or `launch-verification` and can also be started manually. On a private repository the workflow artifact is available to people with repository access. A successful run offers the exact tested Windows ZIP, its SHA-256 checksum and a synthetic sample report. The workflow does not create GitHub Releases. Test the classic Explorer menu separately on a clean Windows 11 x64 desktop.

## Review tools

Run `python Tests/Portable/review_tools.py /absolute/path/to/worker` against the packaged worker on either platform with the PDF test dependencies. On Windows the workflow runs it after the main worker smoke test. The tests inspect title-block attribution, indexed folder results, annotations in PDF coordinates and a single-sheet repair. The staged Mac app includes the required PDFium runtime. The packaged Explorer command uses an additional per-user Directory shell entry. Check both file and folder registrations after installation and removal on a disposable account.

The repair previews and point coordinates are transient. Worker commands `--alignment-preview` and `--alignment-apply` use the same rendered page coordinates as the comparison. A checksum of both paths and page rasters guards against stale selections. Each segment must span at least 10% of its page diagonal, with at least 54% estimated frame overlap after transformation. Verify actual clicks, cancellation and reset on each desktop.

## Release checklist

- Build the ZIPs from the release commit and verify their checksums. Test Finder and Explorer with the exact packaged builds on the target operating systems.
- Include only generated example plans. Exclude client drawings and personal settings.
- Label both packages as 1.3.0 Preview. The Apple Silicon app has not been notarized and the Windows package is unsigned. Windows 10 support remains unverified.

## Zoom quality

Run `python Tests/Portable/vector_export.py /path/to/worker` with the same dependencies as the Windows smoke test. The synthetic A0 sheet has 216 rooms, 6-point labels, quarter-point hatching and two changed outlines. The test checks the report for paths and text, renders a narrow strip at 30×, counts 18 distinct strokes and checks both CSV identifiers and source hashes. A second pair exercises added and removed arcs, diagonal lines and small type at 35× in Overlay and Differences Only.

Analysis stays at a long edge of 2304 pixels. The overlay displays the original A page in gray and uses the detected regions as clipping paths on the registered source sheets. Overlay and Differences Only tint original A or B ink using PDF Screen blending. Change boundaries still follow the detection grid where strokes intersect. Scans, unavailable source forms and masks exceeding 16,000 merged runs retain raster markings. Detail panes clip the originals in the registered A coordinate system. The Mac renderer draws Quartz PDF pages. The portable writer reuses one PDFium form per used source page and streams report objects after the form library. It reads only the pinned PDFium writer's synthetic page references and classic cross-reference table. Recheck this contract when updating PDFium.

Filtered geometry views retain the text-suppressed raster. The portable worker renders annotated pages as bitmaps when their appearance cannot be imported as a stamp. A source scan retains its intrinsic resolution when embedded. Clipping is visual only. Treat overlay, differences-only and detail reports as containing the underlying sheets, including text outside visible crops.
