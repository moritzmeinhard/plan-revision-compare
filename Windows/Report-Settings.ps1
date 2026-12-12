# Separate editor: never launched by the Explorer command.
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'Plan Revision Compare EN'
$json = Join-Path $root 'Report.json'
$logo = Join-Path $root 'Report Logo.jpg'
$form = New-Object Windows.Forms.Form
$form.Text = 'Plan Revision Compare - PDF Settings'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = [Drawing.Size]::new(495,598)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.AutoScaleMode = 'Dpi'
$keys = @('overview','overlay','excerpts','differencesOnly','fullSheets','exceptionSheets','includeUnchanged','ignorePDFText','exportFindingsCSV')
$labels = @('Overview','Overlay','Detail Views (Before and After)','Differences Only',
            'Full Sheets Side by Side','Unmatched or Unaligned Sheets','Show Unchanged Sheets','Ignore PDF text','Export findings CSV')
$keys += 'exportMarkupCopy'
$labels += 'Save marked-up copy of After or File B'
$defaults = @($true,$true,$true,$false,$false,$true,$false,$false,$false,$false)
try {
    $settings = if (Test-Path -LiteralPath $json) { Get-Content -Raw -Encoding UTF8 -LiteralPath $json | ConvertFrom-Json } else { $null }
} catch {
    $form.Dispose()
    throw 'Could not read saved report settings.'
}
$checks = @()
for ($i=0; $i -lt $keys.Count; $i++) {
    $check = New-Object Windows.Forms.CheckBox
    $check.Text = $labels[$i]
    $check.Location = [Drawing.Point]::new(24,(20+$i*32))
    if ($keys[$i] -eq 'exportFindingsCSV') { $check.Location = [Drawing.Point]::new(24,330) }
    $check.AutoSize = $true
    $v = if ($null -ne $settings) { $settings.($keys[$i]) } else { $null }
    if ($keys[$i] -eq 'exportMarkupCopy') { $check.Location = [Drawing.Point]::new(24,508) }
    $check.Checked = if ($keys[$i] -in @('ignorePDFText','exportFindingsCSV','exportMarkupCopy')) { ($v -is [bool]) -and $v } elseif ($null -ne $v) { [bool]$v } else { $defaults[$i] }
    $form.Controls.Add($check)
    $checks += $check
}
$helpText = New-Object Windows.Forms.Label
$helpText.Location = [Drawing.Point]::new(24,277)
$helpText.Size = [Drawing.Size]::new(445,52)
$helpText.Text = 'Geometry review only. Dimensions, legends, safety notes and revisions may be omitted. Scanned and outlined letters are compared.'
$form.Controls.Add($helpText)
$state = @{ newLogo = ''; removeLogo = $false }
$logoStatus = New-Object Windows.Forms.Label
$logoStatus.Location = [Drawing.Point]::new(24,407)
$logoStatus.Size = [Drawing.Size]::new(445,24)
$logoStatus.Text = if (Test-Path -LiteralPath $logo) { 'The logo appears in the report.' } else { 'No logo selected.' }
$form.Controls.Add($logoStatus)
function Button([string]$text, [int]$x, [int]$y, [int]$w) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text
    $b.Location = [Drawing.Point]::new($x,$y)
    $b.Size = [Drawing.Size]::new($w,30)
    $form.Controls.Add($b)
    return $b
}
$choose = Button 'Choose Logo...' 24 370 144
$choose.Add_Click({
    $f = New-Object Windows.Forms.OpenFileDialog
    $f.Filter = 'PNG or JPEG|*.png;*.jpg;*.jpeg'
    if ($f.ShowDialog() -eq 'OK') {
        $state.newLogo = $f.FileName
        $state.removeLogo = $false
        $logoStatus.Text = [IO.Path]::GetFileName($f.FileName)
    }
    $f.Dispose()
})
$remove = Button 'Remove Logo' 177 370 135
$remove.Add_Click({ $state.newLogo = ''; $state.removeLogo = $true; $logoStatus.Text = 'No logo selected.' })
function BrandingField([string]$title, [int]$y, [int]$limit, $value) {
    $label = New-Object Windows.Forms.Label
    $label.Text = $title
    $label.Location = [Drawing.Point]::new(24,($y + 3))
    $label.Size = [Drawing.Size]::new(170,24)
    $form.Controls.Add($label)
    $field = New-Object Windows.Forms.TextBox
    $field.AccessibleName = $title
    $field.Location = [Drawing.Point]::new(198,$y)
    $field.Size = [Drawing.Size]::new(269,24)
    $field.MaxLength = $limit
    if ($value -is [string]) {
        $display = ($value -replace "[\s\p{Cc}\p{Cf}]+"," ").Trim()
        $parts = [Globalization.StringInfo]::new($display)
        if ($parts.LengthInTextElements -gt $limit) { $display = $parts.SubstringByTextElements(0,$limit) }
        $field.Text = $display
    }
    $form.Controls.Add($field)
    return $field
}
$company = BrandingField 'Company name (optional)' 435 60 $settings.companyName
$footer = BrandingField 'Report footer text (optional)' 467 120 $settings.reportFooterText
$save = Button 'Save' 355 548 112
$form.AcceptButton = $save
$repair = Button 'Repair alignment...' 24 548 175
$repair.Add_Click({
    $files = New-Object Windows.Forms.OpenFileDialog
    $files.Multiselect = $true
    $files.Filter = 'Original PDF files|*.pdf'
    $files.Title = 'Select two original PDFs. Repair uses your saved settings.'
    try {
        if ($files.ShowDialog() -eq 'OK') {
            if ($files.FileNames.Count -ne 2) { throw 'Select exactly two PDF files.' }
            Show-Alignment $files.FileNames
        }
    } catch { $null = [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Alignment') }
    finally { $files.Dispose() }
})

function Invoke-AlignmentWorker([string[]]$parameters) {
    $job = New-Object Diagnostics.Process
    $job.StartInfo.FileName = Join-Path $PSScriptRoot 'PlanPortableWorker.exe'
    $job.StartInfo.UseShellExecute = $false
    $job.StartInfo.CreateNoWindow = $true
    $job.StartInfo.RedirectStandardOutput = $true
    $job.StartInfo.RedirectStandardError = $true
    $job.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    $job.StartInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
    $job.StartInfo.Arguments = ($parameters | ForEach-Object { '"' + $_ + '"' }) -join ' '
    try {
        $null = $job.Start()
        $errors = $job.StandardError.ReadToEndAsync()
        $output = $job.StandardOutput.ReadToEnd()
        $job.WaitForExit()
        if ($job.ExitCode -ne 0) { throw $errors.Result.Trim() }
        return $output.Trim()
    } finally { $job.Dispose() }
}

function Show-Alignment([string[]]$paths) {
    $window = New-Object Windows.Forms.Form
    $window.Text = 'Repair alignment'
    $window.StartPosition = 'CenterParent'
    $window.ClientSize = [Drawing.Size]::new(970,525)
    $window.FormBorderStyle = 'FixedDialog'
    $window.MaximizeBox = $false
    $caption = New-Object Windows.Forms.Label
    $caption.Location = [Drawing.Point]::new(14,12)
    $caption.Size = [Drawing.Size]::new(942,58)
    $window.Controls.Add($caption)
    $session = @{ preview = $null; panes = @() }
    foreach ($side in 0,1) {
        $pane = New-Object Windows.Forms.PictureBox
        $pane.BackColor = [Drawing.Color]::White
        $pane.SizeMode = 'StretchImage'
        $pane.Tag = New-Object Collections.ArrayList
        $pane.Add_MouseClick({
            param($sender,$eventArgs)
            if ($sender.Tag.Count -lt 2) {
                $null = $sender.Tag.Add($eventArgs.Location)
                $sender.Invalidate()
            }
        })
        $pane.Add_Paint({
            param($sender,$eventArgs)
            for ($n=0; $n -lt $sender.Tag.Count; $n++) {
                $point = $sender.Tag[$n]
                $eventArgs.Graphics.FillEllipse([Drawing.Brushes]::Navy,$point.X-9,$point.Y-9,18,18)
                $eventArgs.Graphics.DrawString([string]($n+1),$sender.Font,[Drawing.Brushes]::White,$point.X-4,$point.Y-7)
            }
        })
        $session.panes += $pane
        $window.Controls.Add($pane)
    }
    function Load-Pair([int]$index) {
        $preview = Invoke-AlignmentWorker (@('--alignment-preview',[string]$index) + $paths) | ConvertFrom-Json
        $caption.Text = "Pick two widely spaced landmarks in the same order on each drawing. Only this pair will be compared." +
            [Environment]::NewLine + $preview.caption
        foreach ($side in 0,1) {
            $pane = $session.panes[$side]
            $stream = [IO.MemoryStream]::new([Convert]::FromBase64String($preview.images[$side]))
            try {
                $image = [Drawing.Image]::FromStream($stream)
                try { $bitmap = [Drawing.Bitmap]::new($image) } finally { $image.Dispose() }
            } finally { $stream.Dispose() }
            $ratio = [Math]::Min(460.0/$bitmap.Width,380.0/$bitmap.Height)
            $pane.Size = [Drawing.Size]::new([int]($ratio*$bitmap.Width),[int]($ratio*$bitmap.Height))
            $pane.Location = [Drawing.Point]::new([int](245+480*$side-$pane.Width/2),[int](260-$pane.Height/2))
            if ($pane.Image) { $pane.Image.Dispose() }
            $pane.Tag.Clear()
            $pane.Image = $bitmap
        }
        $session.preview = $preview
    }
    function AlignmentButton([string]$label,[int]$left) {
        $button = New-Object Windows.Forms.Button
        $button.Location = [Drawing.Point]::new($left,475)
        $button.Size = [Drawing.Size]::new(175,32)
        $button.Text = $label
        $window.Controls.Add($button)
        return $button
    }
    $cancel = AlignmentButton 'Cancel' 14
    $cancel.DialogResult = 'Cancel'
    $window.CancelButton = $cancel
    $reset = AlignmentButton 'Reset points' 200
    $reset.Add_Click({ foreach ($pane in $session.panes) { $pane.Tag.Clear(); $pane.Invalidate() } })
    $next = AlignmentButton 'Next uncertain pair' 386
    $next.Add_Click({
        try { Load-Pair $session.preview.next }
        catch { $null = [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Alignment') }
    })
    $apply = AlignmentButton 'Compare this pair' 780
    $apply.Add_Click({
        try {
            $parameters = @('--alignment-apply',$session.preview.token)
            foreach ($pane in $session.panes) {
                if ($pane.Tag.Count -ne 2) { throw 'Pick two points on each drawing.' }
                foreach ($point in $pane.Tag) {
                    $parameters += ($point.X / $pane.Width).ToString([Globalization.CultureInfo]::InvariantCulture)
                    $parameters += ($point.Y / $pane.Height).ToString([Globalization.CultureInfo]::InvariantCulture)
                }
            }
            $report = Invoke-AlignmentWorker ($parameters + $paths)
            $null = [Windows.Forms.MessageBox]::Show($report,'Report saved')
            $window.Close()
        } catch { $null = [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Alignment') }
    })
    try {
        Load-Pair 0
        $null = $window.ShowDialog($form)
    } finally {
        foreach ($pane in $session.panes) { if ($pane.Image) { $pane.Image.Dispose() } }
        $window.Dispose()
    }
}
$save.Add_Click({
    $pending = $null
    $failure = 'Could not save report settings.'
    try {
        $out = @{}
        for ($i=0; $i -lt $keys.Count; $i++) { $out[$keys[$i]] = $checks[$i].Checked }
        $out.companyName = ($company.Text -replace '[\s\p{Cc}\p{Cf}]+',' ').Trim()
        $out.reportFooterText = ($footer.Text -replace '[\s\p{Cc}\p{Cf}]+',' ').Trim()
        $null = [IO.Directory]::CreateDirectory($root)
        if ($state.newLogo) {
            $failure = 'Could not import the logo. Choose a readable PNG or JPEG image.'
            if ((Get-Item -LiteralPath $state.newLogo).Length -gt 10000000) {
                $failure = 'The logo exceeds 10 MB.'
                throw $failure
            }
            $source = [Drawing.Image]::FromFile($state.newLogo)
            try {
                if ($source.Width -gt 4096 -or $source.Height -gt 4096) {
                    $failure = 'The logo exceeds 4096 by 4096 pixels.'
                    throw $failure
                }
                $failure = 'Could not save the logo.'
                $ratio = [Math]::Min(1.0,600.0/[Math]::Max($source.Width,$source.Height))
                $bmp = [Drawing.Bitmap]::new([Math]::Max(1,[int]($source.Width*$ratio)),[Math]::Max(1,[int]($source.Height*$ratio)))
                try {
                    $g = [Drawing.Graphics]::FromImage($bmp)
                    try { $g.Clear([Drawing.Color]::White); $g.DrawImage($source,0,0,$bmp.Width,$bmp.Height) }
                    finally { $g.Dispose() }
                    $pending = Join-Path $root ("Report Logo-" + [Guid]::NewGuid().ToString() + ".tmp")
                    $bmp.Save($pending,[Drawing.Imaging.ImageFormat]::Jpeg)
                } finally { $bmp.Dispose() }
            } finally { $source.Dispose() }
            if ([IO.File]::Exists($logo)) { [IO.File]::Replace($pending,$logo,$null) } else { [IO.File]::Move($pending,$logo) }
        } elseif ($state.removeLogo -and (Test-Path -LiteralPath $logo)) {
            $failure = 'Could not remove the logo.'
            Remove-Item -LiteralPath $logo
        }
        $failure = 'Could not save report settings.'
        $pending = Join-Path $root ("Report-" + [Guid]::NewGuid().ToString() + ".tmp")
        [IO.File]::WriteAllText($pending, ($out | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($json)) { [IO.File]::Replace($pending,$json,$null) } else { [IO.File]::Move($pending,$json) }
        $form.Close()
    } catch { $null = [Windows.Forms.MessageBox]::Show($failure,'Settings Not Saved') }
    finally { if ($pending -and (Test-Path -LiteralPath $pending)) { Remove-Item -LiteralPath $pending } }
})
$null = $form.ShowDialog()
$form.Dispose()
