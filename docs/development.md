# Development

- `Sources/PlanEngine/` contains sheet matching, alignment and change detection in Swift.
- `Sources/PlanCore/` contains PDF import, comparison and reporting. macOS uses PDFKit, Core Graphics and Vision. The portable renderer uses PDFium.
- `Sources/PlanWorker/` and `Sources/PlanSettings/` contain the macOS Finder worker and SwiftUI settings.
- `Sources/PlanPortableWorker/` and `Windows/` contain the portable worker, Explorer command, installer and Windows settings.
- `Tests/` contains XCTest cases, synthetic fixtures and end-to-end Windows checks.

## macOS

```sh
swift test -c release
./Scripts/package.sh
```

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

This object-removal experiment uses PDFium in the test harness. The macOS report pipeline gets rendered pixels from Quartz and text selections from PDFKit. It has no equivalent object-removal pass. Both workers keep the revision finding on the primary map. The regression also exercises adjacent drawing changes, duplicate revision labels, rotated pages and image-only scans, and follows the finding links in both directions.

## Windows build

Use native x64 Developer PowerShell for Visual Studio 2022, Swift 6.2.3 and the x64 PDFium build pinned in the workflow. See [Windows build instructions](../Windows/README.md).

The [launch verification workflow](../.github/workflows/windows-preview.yml) runs on pushes to `main` or `launch-verification` and can also be started manually. On a private repository the workflow artifact is available to people with repository access. A successful run offers the exact tested Windows ZIP, its SHA-256 checksum and a synthetic sample report. The workflow does not create GitHub Releases. Test the classic Explorer menu separately on a clean Windows 11 x64 desktop.

## Release checklist

- Build the ZIPs from the release commit and verify their checksums. Test Finder and Explorer with the exact packaged builds on the target operating systems.
- Include only generated example plans. Exclude client drawings and personal settings.
- Label both packages as 1.3.0 Preview. The Apple Silicon app has not been notarized and the Windows package is unsigned. Windows 10 support remains unverified.
