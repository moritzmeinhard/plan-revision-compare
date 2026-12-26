# Controlled Windows pilot

**Decision: evaluation only.** Use synthetic inputs on an approved test account. The build is unsigned. Do not send project files, settings, branding or reports to GitHub. Give IT the exact commit, Actions run and separately recorded ZIP SHA-256. A previous Release download may differ.

## Installation and rollback

1. Have IT check the archive against the trusted build record with `Get-FileHash -Algorithm SHA256`. The extracted SHA256SUMS.txt lists individual files for inventory. An inventory shipped inside an archive cannot authenticate its publisher.
2. Keep the current extracted folder intact. With approval, run its Uninstall.cmd as the same standard user. This unregisters the command. Do not remove the settings directory.
3. Extract the entire new archive into a separate stable local directory. Run Install.cmd once. Stop on any OS or policy block. Leave PowerShell policy unchanged. The settings editor is optional.
4. Verify one Explorer command using the two PDFs in Examples. Run twice. Check distinct reports, links, source hashes and unchanged preferences. Test one folder pair separately.
5. For rollback, run the new Uninstall.cmd, then the old Install.cmd from the retained directory. Confirm a single menu command and repeat the example export. Report failures privately using synthetic examples.

## Data boundary

- The worker compares locally. Explorer starts a separate process with the current user's permissions. There is no dedicated parser sandbox. Use only approved inputs. OS sync, endpoint monitoring, backups and remote shares are outside the worker.
- Reports can embed **both original sheets**, including selectable text beyond the visible clipping area. Differences Only and Ignore PDF text are not redaction tools. A markup PDF is a copy of the comparison-side plan. Apply the same access and retention controls to every output as to both originals.
- Report, CSV, annotation PDF and note each claim unique names. They are separate writes. Confirm all requested outputs before distribution. The folder index includes filenames and links. Temporary report streams can remain after a forced quit. Check the output directory under the same retention policy.
- Windows settings and optional logo live under `%LOCALAPPDATA%\Plan Revision Compare EN`. Unregistering leaves them in place. Use local, fully downloaded regular files. Reparse-point inputs are refused. Each source is limited to 250 pages and 256 MiB. Settings JSON is limited to 1 MiB.
- Identity, size and modification time checks catch normal file replacement. They are not a lock. Work on stable copies. Re-run after edits. The engine samples the long edge at 2304 pixels. Sharp output cannot recover a missed change. Verify dimensions, legends, scans, partial coverage and uncertain alignment against both originals.

## Gates before broad deployment

| Owner | Evidence required |
| --- | --- |
| IT security | Review source, parser isolation, dependency versions, licenses and current advisories. Record a patch owner, response times, signed build provenance and signing policy for executables, DLLs and scripts. |
| Desktop engineering | Test approved managed delivery, least-privilege file permissions, update and rollback on representative Windows 11 images with endpoint controls enabled. Verify the real Explorer menu, optional editor, offline traffic monitoring and no extra menu registrations. |
| Document control | Approve storage, access, retention and sharing of embedded plan data. Test read-only, long, Unicode and synchronized paths under actual company policy. |
| Engineering QA | Use an approved local set with known additions, removals, dimensions and unchanged sheets. Quantify missed changes and false positives by sheet type. Agree acceptance criteria before relying on results. |

A successful Windows Server CI job covers packaging, registration and worker calls. It does not certify the interactive Windows 11 shell, corporate controls or engineering completeness.
