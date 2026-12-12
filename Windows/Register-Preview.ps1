# Explicit preview registration on your own test PC only. No signing or trust changes.
[CmdletBinding()]
param([switch]$Unregister)
$ErrorActionPreference = 'Stop'
$id = '{FDC1218D-3491-4BAA-862D-48683D2869F3}'
$classes = 'HKCU:\Software\Classes'
$com = "$classes\CLSID\$id"
$menu = "$classes\SystemFileAssociations\.pdf\shell\PlanRevisionCompareEN"
$folderMenu = "$classes\Directory\shell\PlanRevisionCompareEN"
$label = 'Compare Plan Revisions'
$owned = 'PlanRevisionCompare EN Preview'
foreach ($key in @($com,$menu,$folderMenu)) {
    if ((Test-Path $key) -and (Get-ItemPropertyValue $key -Name OwnerTag -ErrorAction SilentlyContinue) -ne $owned) {
        throw 'A registration exists that this script does not own.'
    }
}
if ($Unregister) {
    foreach ($key in @($folderMenu,$menu,$com)) { if (Test-Path $key) { Remove-Item -LiteralPath $key -Recurse } }
    return
}
foreach ($file in @('PlanPortableWorker.exe','PlanExplorerEN.dll','pdfium.dll','swiftCore.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $file) -PathType Leaf)) {
        throw "The preview package is missing $file."
    }
}
foreach ($key in @($com,$menu,$folderMenu)) {
    if (-not (Test-Path $key)) { $null = New-Item -Path $key -Force }
    $null = New-ItemProperty -Path $key -Name 'OwnerTag' -Value $owned -PropertyType String -Force
}
$server = "$com\InprocServer32"
$null = New-Item -Path $server -Force
Set-Item -LiteralPath $server -Value (Join-Path $PSScriptRoot 'PlanExplorerEN.dll')
$null = New-ItemProperty -Path $server -Name 'ThreadingModel' -Value 'Apartment' -PropertyType String -Force
Set-Item -LiteralPath $folderMenu -Value $label
$null = New-ItemProperty -Path $folderMenu -Name 'ExplorerCommandHandler' -Value $id -PropertyType String -Force
$null = New-ItemProperty -Path $folderMenu -Name 'MultiSelectModel' -Value 'Player' -PropertyType String -Force
Set-Item -LiteralPath $menu -Value $label
$null = New-ItemProperty -Path $menu -Name 'ExplorerCommandHandler' -Value $id -PropertyType String -Force
$null = New-ItemProperty -Path $menu -Name 'MultiSelectModel' -Value 'Player' -PropertyType String -Force
'Registered for this user. In Windows 11 check "Show more options".'
