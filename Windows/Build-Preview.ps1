# Use in a native x64 Visual Studio developer PowerShell with Swift 6.2+.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PdfiumDirectory,
    [Parameter(Mandatory)][string]$SwiftRuntimeDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitProcess -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'Build-Preview requires a native x64 Windows build host.'
}
if ($env:VSCMD_ARG_TGT_ARCH -notin @('x64','amd64')) { throw 'Open an x64 Visual Studio developer PowerShell.' }
$root = Split-Path -Parent $PSScriptRoot
$null = Get-Command swift, cl.exe
$runtime = @(Get-ChildItem (Resolve-Path $SwiftRuntimeDirectory) -Filter '*.dll' -File)
if (-not ($runtime | Where-Object Name -eq 'swiftCore.dll')) { throw 'Set the Swift x64 runtime DLL directory.' }
$pdfium = (Resolve-Path (Join-Path $PdfiumDirectory 'pdfium.dll')).Path
if (Test-Path $OutputDirectory) { throw 'Choose a new, empty output directory path.' }
$out = [IO.Path]::GetFullPath($OutputDirectory)
Push-Location $root
try {
    swift build -c release --product PlanPortableWorker
    if ($LASTEXITCODE -ne 0) { throw 'Swift build failed.' }
    $bin = (swift build -c release --show-bin-path | Select-Object -Last 1).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not resolve worker binary.' }
    $null = New-Item -Path $out -ItemType Directory
    Push-Location $out
    try {
        cl.exe /nologo /utf-8 /std:c++17 /EHsc /GS /guard:cf /sdl /LD /MT (Join-Path $PSScriptRoot 'Explorer.cpp') /link /DYNAMICBASE /HIGHENTROPYVA /NXCOMPAT /GUARD:CF /OUT:PlanExplorerEN.dll ('/DEF:' + (Join-Path $PSScriptRoot 'Explorer.def')) shlwapi.lib ole32.lib uuid.lib
        if ($LASTEXITCODE -ne 0) { throw 'Explorer handler build failed.' }
        cl.exe /nologo /utf-8 /std:c++17 /EHsc /GS /guard:cf /sdl /MT (Join-Path $PSScriptRoot 'Setup.cpp') /link /DYNAMICBASE /HIGHENTROPYVA /NXCOMPAT /GUARD:CF /OUT:PlanSetupEN.exe advapi32.lib shell32.lib
        if ($LASTEXITCODE -ne 0) { throw 'Per-user setup build failed.' }

        Remove-Item -LiteralPath 'Explorer.obj','Setup.obj','PlanExplorerEN.lib','PlanExplorerEN.exp' -ErrorAction SilentlyContinue
    } finally { Pop-Location }
    Copy-Item -LiteralPath (Join-Path $bin 'PlanPortableWorker.exe') -Destination $out
    Copy-Item -LiteralPath $pdfium -Destination $out
    $runtime | Copy-Item -Destination $out
    foreach ($script in @('Register-Preview.ps1','Report-Settings.ps1','README.md')) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $script) -Destination $out }
    Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination $out
    # Distributing this folder also requires the exact runtime/PDFium notices for the chosen binaries.
} finally { Pop-Location }
