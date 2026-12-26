# Plan Revision Compare

Compare two revisions of a construction drawing PDF directly from Finder or Windows Explorer. The app creates an offline PDF report beside your plans, with a sheet index, color-coded changes and clickable detail views. It does not modify the source PDFs.

**Pilot build.** Compare stable, trusted files of up to 256 MiB and 250 pages each. Reports may contain complete source sheets behind clipped views. Protect them like the originals. See the [IT evaluation and rollback checklist](docs/pilot.md).

## Demo

![On macOS, two PDFs are selected in Finder and compared through Quick Actions. The resulting PDF shows a new garage storage room and an enlarged bedroom window.](docs/demo.gif)

Original drawing: Jay Osborne / FreeFarmhouse, [American Farmhouse Extended Plans, sheet A1.0 (2021)](https://www.freefarmhouse.com/uploads/b/244cd9c0-4894-11ea-8aad-9b21e8eb84db/American%20Farmhouse%20Extended%202021-12-25.pdf#page=3), [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The garage partition and bedroom window were edited for this AI-assisted demo; they are not an official revision. The demo GIF is licensed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).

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

The detail views use the space around each finding to show nearby labels and geometry at the same magnification on both sides. The full sheet is compared, including dimensions, legends and visible revision fields. A changed digit in a revision box remains a numbered finding because the rendered page alone cannot establish that the change is purely administrative.

### Review and hand off findings

- The overview puts sheets needing a coverage or alignment check first, then sheets with detected changes, then sheets with no visible differences. Review warnings before relying on the report. Finding IDs still link to their plan locations.
- In the full comparison, a detail view can show the old and new wording when native PDF text can be associated with that finding. The app does not infer a value from a scan or from shapes that merely look like text. Check the original drawing before relying on an extracted value.
- Enable **Export findings CSV** in settings to save an Excel-readable checklist next to the PDF. Finding IDs match the report. Status and Comment are blank for reviewers. If Excel opens everything in one column, use **Data → From Text/CSV** and choose comma as the delimiter.

### Compare folders

Select two sibling folders and use the same command. Open `Index.html` in the new `Folder Comparison` folder next to them. It links to each completed report and lists missing, ambiguous and failed pairs. File A and File B follow alphabetical folder order. The worker considers visible, regular PDFs directly inside each folder. It matches unique names case-insensitively after removing explicit trailing revision tags. Duplicate keys require review. Keep unrelated exports outside the selected folders.

Within each sheet, detail views put confirmed title-block fields last. This requires isolated native revision or issue-date text, stable sheet and scale labels in the lower right, and matching background geometry. All other findings keep their ordinary priority and every finding keeps its original identifier.

### Repair an uncertain alignment

For a matched sheet marked **Alignment uncertain**, open settings and choose **Repair alignment…**. Select the same two original PDFs from one folder. Use **Next uncertain pair** to move through a set. Choose two widely spaced fixed landmarks in the first drawing, then the corresponding two in the same order in the second drawing. Use **Reset points** or **Cancel** to start over or leave.

**Compare this pair** writes a new report for the displayed pages using the saved views. The alignment applies translation, rotation and uniform scale. Check the overlay against another landmark. Two points alone cannot validate a match. The report identifies manual alignment and subsequent comparisons start fresh. Resolve ambiguous sheet identity separately before alignment.

### PDF comments

Enable **Save marked-up copy of After or File B** to create a separate PDF with square annotations. Each comment identifies the finding and its change type. With unknown order the copy uses File B. The worker skips scans, manually aligned sheets, uncertain pairs and partially aligned pages and lists skipped items in a text file beside the report. Signed or encrypted files cannot be exported as marked copies.

### Report branding

Save an optional **Company name** and **Report footer text** in settings alongside the logo. They are reused on future reports without another prompt. For example, enter your firm name and `Internal review only`. Leave the fields blank to omit them; the app does not assign a copyright or approval status.

### Geometry review

In settings, enable **Ignore PDF text** for a geometry review. The choice is saved for the next Finder or Explorer comparison and starts off for new and existing users. Printed dimensions, legend entries, safety notes and revision numbers can disappear from the findings. Turn the option off for a complete rendered-page comparison.

On supported vector sheets the overlay and detail views show geometry, including lines behind letters. Full Sheets shows the originals. Scans and lettering drawn as paths stay in scope. If either sheet contains content the worker cannot separate safely, it compares both sheets in full and flags the pair in the report.

## What the comparison can and cannot tell you

- Works with single sheets, multi-page sets and scans. Reordered sheets are paired where the match is clear; uncertain pairs are flagged.
- With known revision order, green marks additions, red marks removals, and yellow indicates confidently paired changes. Pick which views are included and optionally add your own logo.
- It compares what is rendered on the page, not CAD objects, hidden layers, comments or metadata. Tiny changes may not register. Shadows and skew can produce extra findings on scans. Verify the report against the originals for professional use.
- No uploads or telemetry from the app. A folder synced by a third-party service follows that service’s settings.

## Build and contribute

- [Installation and troubleshooting](docs/installation.md)
- [Builds, architecture and tests](docs/development.md)
- [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [MIT License](LICENSE)
