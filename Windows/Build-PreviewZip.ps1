[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildDirectory,
    [Parameter(Mandatory)][string]$PdfiumArchiveDirectory,
    [Parameter(Mandatory)][string]$SwiftRuntimeDirectory,
    [Parameter(Mandatory)][string]$ZipPath,
    [string]$DumpbinPath
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = (Resolve-Path -LiteralPath $BuildDirectory).Path
$runtime = (Resolve-Path -LiteralPath $SwiftRuntimeDirectory).Path
$swift = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Swift-Runtime-Notices.json') -Raw | ConvertFrom-Json -AsHashtable
$pdfium = (Resolve-Path -LiteralPath $PdfiumArchiveDirectory).Path
$zip = [IO.Path]::GetFullPath($ZipPath)
$stage = Join-Path (Split-Path -Parent $zip) 'PRC-EN-Preview-Payload'
if ((Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath $stage)) {
    throw 'Packaging needs new staging and ZIP paths.'
}

# Inspect normal and delay-loaded PE dependencies with the Visual Studio tool.
# Resolve Swift DLLs from the exact selected runtime. VC DLLs are a documented
# system prerequisite from Microsoft's official redistributable installer.
$dump = if ($DumpbinPath) { (Resolve-Path -LiteralPath $DumpbinPath).Path }
        else { (Get-Command dumpbin.exe -ErrorAction Stop).Source }
$queue = [Collections.Generic.Queue[string]]::new()
foreach ($name in @('PlanPortableWorker.exe','PlanExplorerEN.dll','pdfium.dll','PlanSetupEN.exe')) {
    $queue.Enqueue((Resolve-Path -LiteralPath (Join-Path $build $name)).Path)
}
$payload = @{}
$vcPrerequisites = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
while ($queue.Count) {
    $file = $queue.Dequeue()
    $name = Split-Path -Leaf $file
    if ($payload.ContainsKey($name)) { continue }
    $payload[$name] = $file
    $imports = & $dump /nologo /dependents $file
    if ($LASTEXITCODE -ne 0) { throw "Cannot inspect DLL dependencies for $name." }
    $libraries = @($imports | ForEach-Object {
        if ($_ -match '^\s+([A-Za-z0-9._-]+\.dll)\s*$') { $Matches[1] }
    })
    if ($libraries.Count -eq 0) { throw "No readable PE import listing for $name." }
    foreach ($dll in $libraries) {
        if ($payload.ContainsKey($dll) -or $dll -match '^(api|ext)-ms-') { continue }
        $runtimeFile = Join-Path $runtime $dll
        if ($dll -match '^(concrt|msvcp|vccorlib|vcruntime)[0-9]') {
            if (!(Test-Path -LiteralPath (Join-Path "$env:SystemRoot\System32" $dll) -PathType Leaf)) {
                throw "Install the official Microsoft Visual C++ x64 Redistributable on the test runner ($dll missing)."
            }
            $null = $vcPrerequisites.Add($dll)
        } elseif (Test-Path -LiteralPath $runtimeFile -PathType Leaf) {
            $expected = $swift.runtimeSHA256[$dll.ToLowerInvariant()]
            if (!$expected -or (Get-FileHash -LiteralPath $runtimeFile -Algorithm SHA256).Hash -ne $expected) {
                throw "Swift runtime DLL $dll differs from the audited 6.2.3 Windows x64 release."
            }
            $queue.Enqueue($runtimeFile)
        } elseif (($dll -ne 'icu.dll' -and $dll -match '^(swift|foundation|dispatch|blocksruntime|icu|_swift)') -or
                  !(Test-Path -LiteralPath (Join-Path "$env:SystemRoot\System32" $dll) -PathType Leaf)) {
            throw "Dependency $dll of $name is not available from its approved runtime."
        }
    }
}
Write-Host "Required package binaries: $((@($payload.Keys) | Sort-Object) -join ', ')"
if ($vcPrerequisites.Count) {
    Write-Host "Official Microsoft Visual C++ x64 Redistributable is a prerequisite: $((@($vcPrerequisites) | Sort-Object) -join ', ')"
}
if (!$payload.ContainsKey('swiftCore.dll')) { throw 'Unrecognized Swift dependency listing.' }

$pdfiumLicense = Get-Item -LiteralPath (Join-Path $pdfium 'LICENSE')
$pdfiumThirdParty = @(Get-ChildItem -LiteralPath (Join-Path $pdfium 'licenses') -Recurse -File)
if ($pdfiumLicense.Length -eq 0 -or $pdfiumThirdParty.Count -eq 0) {
    throw 'PDFium: the pinned archive is missing its bundled licenses.'
}
$null = New-Item -ItemType Directory -Path $stage
$payload.Values | ForEach-Object { Copy-Item -LiteralPath $_ -Destination $stage }
foreach ($script in @('Report-Settings.ps1','Start Here.txt')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $script) -Destination $stage
}
foreach ($launcher in @('Install.cmd','Uninstall.cmd')) {
    $source = Join-Path $PSScriptRoot $launcher
    [IO.File]::WriteAllLines((Join-Path $stage $launcher), [IO.File]::ReadAllLines($source), [Text.Encoding]::ASCII)
}
$licenses = Join-Path $stage 'Licenses'
$null = New-Item -ItemType Directory -Path $licenses
Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination $licenses
$pdfiumNotices = Join-Path $licenses 'PDFium-8193'
$null = New-Item -ItemType Directory -Path $pdfiumNotices
Copy-Item -LiteralPath $pdfiumLicense.FullName -Destination $pdfiumNotices
Copy-Item -LiteralPath (Join-Path $pdfium 'licenses') -Destination $pdfiumNotices -Recurse

$swiftNotices = Join-Path $licenses 'Swift-6.2.3'
$null = New-Item -ItemType Directory -Path $swiftNotices
foreach ($notice in $swift.notices) {
    $target = Join-Path $swiftNotices $notice.name
    Invoke-WebRequest $notice.url -OutFile $target
    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $notice.sha256) {
        throw "Exact Swift runtime notice could not be verified: $($notice.name)."
    }
}
$examples = Join-Path $stage 'Examples'
python (Join-Path $root 'Tests\Portable\fixtures.py') $examples --example-pair
if ($LASTEXITCODE -ne 0) { throw 'Synthetic example generation failed.' }
# Inventory of the shipped payload for IT verification against the CI archive hash.
$inventory = Get-ChildItem -LiteralPath $stage -File -Recurse | Sort-Object FullName | ForEach-Object {
    $relative = [IO.Path]::GetRelativePath($stage, $_.FullName).Replace('\','/')
    $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $relative"
}
$inventory | Set-Content -LiteralPath (Join-Path $stage 'SHA256SUMS.txt') -Encoding utf8NoBOM
Compress-Archive -Path "$stage\*" -DestinationPath $zip -CompressionLevel Optimal
# Leave space for the outer GitHub artifact wrapper under the 120 MB cap.
if ((Get-Item -LiteralPath $zip).Length -gt 119000000) { throw 'Preview ZIP exceeds the size limit.' }
Write-Host "Prepared preview ZIP: $(Split-Path -Leaf $zip)"
