# Plan Revision Compare

Compare two revisions of a construction drawing PDF directly from Finder or Windows Explorer. The app creates an offline PDF report beside your plans, with a sheet index, color-coded changes and clickable detail views. It does not modify the source PDFs.

## Downloads

Plan Revision Compare 1.3.0 Preview is the first English public edition. Get the platform ZIPs from [GitHub Releases](../../releases).

| Platform | Preview |
| --- | --- |
| macOS 14 or newer | Apple Silicon. Source build also available. |
| Windows 11 | x64 (Intel or AMD). |

Windows 10, Intel Macs and Windows ARM64 remain unverified.

The macOS preview is ad-hoc signed, **not notarized**. If your Mac blocks it, use the local source build or wait for a notarized download. The Windows preview is unsigned. If Windows or your organization blocks it, stop and follow your IT policy. Do not disable system protections.

## Compare two plans

1. Put the two local PDFs in the same folder and select them.
2. **Mac:** right-click → **Quick Actions** → **Compare Plan Revisions**. **Windows 11:** right-click → **Show more options** → **Compare Plan Revisions**.
3. Open the newly generated `Plan Comparison.pdf` report in the same folder.

Give the files a shared base name such as `Ground Floor REV-1.pdf` and `Ground Floor REV-2.pdf` so the app can label before and after. If it cannot establish revision order, the report uses neutral file labels. Click a numbered finding to see the before/after details; click the same number in the detail view to go back when the corresponding plan view is included.

## What the comparison can and cannot tell you

- Works with single sheets, multi-page sets and scans. Reordered sheets are paired where the match is clear; uncertain pairs are flagged.
- With known revision order, green marks additions, red marks removals, and yellow indicates confidently paired changes. Pick which views are included and optionally add your own logo.
- It compares what is rendered on the page, not CAD objects, hidden layers, comments or metadata. Tiny changes may not register. Shadows and skew can produce extra findings on scans. Verify the report against the originals for professional use.
- No uploads or telemetry from the app. A folder synced by a third-party service follows that service’s settings.

## Build and contribute

- [Installation and troubleshooting](docs/installation.md)
- [Builds, architecture and tests](docs/development.md)
- [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [MIT License](LICENSE)
