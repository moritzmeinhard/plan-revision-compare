# Changelog

## Unreleased

- Check source identity and metadata before publishing. Reject duplicate hard links and oversized inputs on both platforms.
- Publish validated markup PDFs and notes under collision-safe names alongside reports and CSV files.
- Test partial Windows extraction, reinstall and payload checksums. Hide the Explorer command for mixed file and folder selections.

- Render colored changes from the original drawing on supported vector sheets in Overlay and Differences Only.

- Preserve source drawing vectors in full-comparison overlays, detail views and full sheets.

- Group verified title-block fields at the end of each sheet's detail views.
- Compare two sibling folders from Finder or Explorer and open the local HTML index.
- Optionally save an annotated copy of the newer file or File B.
- Repair an uncertain sheet alignment once with two pairs of corresponding points in settings.

- Prioritize sheets needing a coverage or alignment check in the PDF overview.
- Show directly attributable before/after PDF text in detail views.
- Add an optional findings CSV with editable status and comment columns.
- Add optional company and footer text to report branding.
- Added the optional **Ignore PDF text** geometry review on Mac and Windows. Each supported pair omits ordinary PDF text objects. Complex and scanned pairs use full comparison.

- Before/after excerpts on both platforms use spare space in each pane for surrounding drawing context at the original detail magnification. Every detected finding retains its number and links.
- Added synthetic report checks for revision digits sharing a finding with an independent vector change, duplicate labels, rotated sheets and scans.

## 1.3.0 Preview

- First English public edition. The Finder and Explorer commands, PDF reports and filenames, settings, installers, and synthetic examples are in English.
- Separate app, shell registration and settings identities allow the English edition to coexist with the private edition.
- macOS Apple Silicon preview for macOS 14 or newer. The app is ad-hoc signed and has not been notarized.
- Unsigned Windows 11 x64 preview. Windows 10 compatibility remains unverified.
