# Installation

## macOS (Apple Silicon preview)

The preview targets macOS 14 or newer on Apple Silicon. The ZIP is ad-hoc signed and has not been notarized. Extract it and run `Install.command` if macOS allows it. If macOS blocks the preview, use the local source build.

With Xcode or Command Line Tools installed, run these commands from the source checkout.

```sh
./Scripts/build.sh
./Scripts/Install.command
```

The installer places `Plan Revision Compare EN.app` in `~/Applications` and `Compare Plan Revisions.workflow` in `~/Library/Services`. Select the synthetic PDFs in `Examples`, then right-click and choose **Quick Actions → Compare Plan Revisions**. If the command is missing, check **Quick Actions → Customize** or the Finder extensions in System Settings.

Open the app to choose report views and a local PNG or JPEG logo. Settings are saved in `~/Library/Application Support/Plan Revision Compare EN`.

To uninstall, remove the English app and Quick Action from their locations above. Existing PDF reports and settings stay in place.

## Windows 11 x64 preview

1. Extract the entire ZIP into a permanent local folder.
2. For an update of the English edition, run `Uninstall.cmd` from its previous folder before removing it. If Explorer still holds the old files open, restart Windows before deleting that folder.
3. Run `Install.cmd` in the new folder as your regular user. Keep that folder. If Windows or your organization blocks the unsigned preview, stop.
4. Select both synthetic PDFs in `Examples`. Right-click, open **Show more options**, and choose **Compare Plan Revisions**. Open `Plan Comparison.pdf` beside the inputs.

The package requires the [Microsoft Visual C++ x64 v14 runtime](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/). Run `Report-Settings.ps1` to choose views or add a logo if your PowerShell policy permits. Settings are saved in `%LOCALAPPDATA%\Plan Revision Compare EN`.

To uninstall, run `Uninstall.cmd` before removing the unpacked program folder. Existing PDF reports and settings stay in place.

## Check a download

Match the exact ZIP filename and SHA-256 hash in the checksum file supplied with the download.

- macOS: `shasum -a 256 <download.zip>`
- Windows PowerShell: `Get-FileHash <download.zip> -Algorithm SHA256`
