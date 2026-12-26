# WatchBridge Local Preflight - read-only Windows diagnostic
# Original diagnostic for AXIOMZERO-lab/reloj; no Apple login or provisioning.
# It never loads a DLL, reads account/session files, or changes device settings.
[CmdletBinding()]
param([switch]$SelfTest, [switch]$ReportOnly)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ImageArchitecture([string]$Path) {
    $stream = $null
    $reader = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $reader = New-Object IO.BinaryReader($stream)
        if ($stream.Length -lt 70 -or $reader.ReadUInt16() -ne 0x5A4D) { return 'invalid' }
        $stream.Position = 0x3C
        $pe = [int64]$reader.ReadUInt32()
        if ($pe -lt 64 -or $pe -gt ($stream.Length - 6)) { return 'invalid' }
        $stream.Position = $pe
        if ($reader.ReadUInt32() -ne 0x00004550) { return 'invalid' }
        switch ($reader.ReadUInt16()) {
            0x8664 { return 'x64' }
            0x014c { return 'x86' }
            0xAA64 { return 'arm64' }
            default { return 'unknown' }
        }
    } catch { return 'unreadable' }
    finally {
        if ($null -ne $reader) { $reader.Dispose() }
        elseif ($null -ne $stream) { $stream.Dispose() }
    }
}

function Get-AppleSignature([string]$Path) {
    try {
        $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
        if ($signature.Status -ne 'Valid') { return [string]$signature.Status }
        if ($null -eq $signature.SignerCertificate) { return 'unknown publisher' }
        # Do not return the full certificate or any machine/account identifiers.
        if ($signature.SignerCertificate.Subject -match '(?i)(^|,\s*)(CN|O)=Apple Inc\.?(,|$)') {
            return 'valid Apple signature'
        }
        return 'different publisher'
    } catch { return 'unverified' }
}

function Get-SafeVersion([string]$Path) {
    try {
        $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        if ($version.FileVersion -match '^\s*(\d+(?:\.\d+){0,4})') { return $Matches[1] }
    } catch {}
    return 'unknown'
}

function Get-InstalledApplePackages {
    $packages = New-Object 'System.Collections.Generic.List[object]'
    $status = 'available'
    foreach ($name in @('AppleInc.iTunes','AppleInc.iCloud','AppleInc.AppleDevices')) {
        try {
            foreach ($package in @(Get-AppxPackage -Name $name -ErrorAction Stop)) {
                if ($null -ne $package) {
                    $packages.Add([pscustomobject]@{ Name=$name; Location=[string]$package.InstallLocation })
                }
            }
        } catch { $status = 'incomplete' }
    }
    [pscustomobject]@{ Status=$status; Packages=@($packages.ToArray()) }
}

function Add-Root($Roots, [string]$Base, [string]$Suffix, [string]$Kind) {
    if ([string]::IsNullOrWhiteSpace($Base)) { return }
    $path = if ([string]::IsNullOrWhiteSpace($Suffix)) { $Base } else { Join-Path $Base $Suffix }
    $Roots.Add([pscustomobject]@{ Path=$path; Kind=$Kind })
}

function Get-AppleLibraryCandidates($Packages) {
    $roots = New-Object 'System.Collections.Generic.List[object]'
    foreach ($base in @($env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)'), $env:ProgramW6432)) {
        foreach ($relative in @('iTunes','Apple','iCloud','Common Files\Apple\Apple Application Support','Common Files\Apple\Internet Services','Common Files\Apple\Apple Mobile Device Support')) {
            Add-Root $roots $base $relative 'desktop'
        }
    }
    foreach ($base in @($env:CommonProgramFiles, [Environment]::GetEnvironmentVariable('CommonProgramFiles(x86)'), $env:CommonProgramW6432)) {
        foreach ($relative in @('Apple\Apple Application Support','Apple\Internet Services','Apple\Apple Mobile Device Support')) {
            Add-Root $roots $base $relative 'desktop'
        }
    }
    foreach ($package in $Packages) {
        foreach ($relative in @('','iTunes','Apple Application Support','Internet Services',
            'VFS\ProgramFilesX64\iTunes','VFS\ProgramFilesX86\iTunes',
            'VFS\ProgramFilesCommonX64\Apple\Apple Application Support','VFS\ProgramFilesCommonX86\Apple\Apple Application Support',
            'VFS\ProgramFilesCommonX64\Apple\Internet Services','VFS\ProgramFilesCommonX86\Apple\Internet Services')) {
            Add-Root $roots $package.Location $relative 'Microsoft Store'
        }
    }
    $seen = @{}
    $result = New-Object 'System.Collections.Generic.List[object]'
    $access = 'known paths checked'
    foreach ($root in $roots) {
        foreach ($name in @('CoreADI64.dll','CoreADI.dll','AOSKit.dll')) {
            $path = Join-Path $root.Path $name
            if ($seen.ContainsKey($path)) { continue }
            $seen[$path] = $true
            try {
                if (Test-Path -LiteralPath $path -PathType Leaf -ErrorAction Stop) {
                    $result.Add([pscustomobject]@{ Name=$name; Origin=$root.Kind; Path=$path })
                }
            } catch { $access = 'some paths inaccessible' }
        }
    }
    [pscustomobject]@{ Access=$access; Files=@($result.ToArray()) }
}

function Get-ServiceState([string]$Name) {
    try { return [string](Get-Service -Name $Name -ErrorAction Stop).Status }
    catch {
        try { return [string](Get-Service -DisplayName $Name -ErrorAction Stop).Status }
        catch { return 'not found or unavailable' }
    }
}

function Get-ProxyIndicator {
    $proxyEnv = $false
    foreach ($name in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY')) {
        if (-not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) { $proxyEnv = $true }
    }
    $manualProxy = 'unknown'
    try {
        $reg = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        $property = $reg.PSObject.Properties['ProxyEnable']
        if ($null -ne $property) { $manualProxy = if ($property.Value -eq 1) { 'enabled' } else { 'disabled' } }
    } catch {}
    [pscustomobject]@{ ProxyEnvironment=$proxyEnv; ManualProxy=$manualProxy }
}

function New-SafeReport {
    $installed = Get-InstalledApplePackages
    $candidates = Get-AppleLibraryCandidates $installed.Packages
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('WatchBridge Local Preflight 1.0')
    $lines.Add('Read-only report; no Apple ID, tokens, device IDs, paths or login attempts.')
    $lines.Add('Windows architecture: ' + $(if ([Environment]::Is64BitOperatingSystem) {'64-bit'} else {'32-bit'}))
    $lines.Add('Apple Mobile Device Service: ' + (Get-ServiceState 'Apple Mobile Device Service'))
    $lines.Add('Windows Time service: ' + (Get-ServiceState 'W32Time'))
    $proxy = Get-ProxyIndicator
    $lines.Add('Proxy environment variables present: ' + $proxy.ProxyEnvironment)
    $lines.Add('Windows manual proxy: ' + $proxy.ManualProxy)
    $lines.Add('Store package inspection: ' + $installed.Status)
    foreach ($name in @('AppleInc.iTunes','AppleInc.iCloud','AppleInc.AppleDevices')) {
        $found = @($installed.Packages | Where-Object { $_.Name -eq $name }).Count -gt 0
        $lines.Add($name + ': ' + $(if ($found) {'detected'} else {'not detected in current user Store packages'}))
    }
    $lines.Add('Local Apple library search: ' + $candidates.Access)
    $usable = 0
    foreach ($file in $candidates.Files) {
        $architecture = Get-ImageArchitecture $file.Path
        $signature = Get-AppleSignature $file.Path
        $version = Get-SafeVersion $file.Path
        $lines.Add(('{0} | {1} | {2} | version {3} | {4}' -f $file.Name,$file.Origin,$architecture,$version,$signature))
        if ($file.Name -like 'CoreADI*' -and $architecture -eq 'x64' -and $signature -eq 'valid Apple signature') { $usable++ }
    }
    if ($candidates.Files.Count -eq 0) { $lines.Add('No candidate DLLs detected in the checked locations; this is not proof of absence.') }
    $lines.Add('Signed x64 CoreADI candidates: ' + $usable)
    if ($usable -gt 0) {
        $lines.Add('Result: local native-provider research is plausible. Authentication compatibility remains untested.')
    } else {
        $lines.Add('Result: local native-provider prerequisites not verified. No installation recommended yet.')
    }
    $lines.Add('No DLL was loaded or executed. No provisioning, remote authentication, or device modification occurred.')
    return ($lines -join [Environment]::NewLine)
}

function Invoke-SelfTest {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('watchbridge-preflight-' + [Guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $tmp)
        $path = Join-Path $tmp 'test.dll'
        $bytes = New-Object byte[] 70
        $bytes[0] = 0x4D; $bytes[1] = 0x5A; $bytes[60] = 64
        $bytes[64] = 0x50; $bytes[65] = 0x45
        $bytes[68] = 0x64; $bytes[69] = 0x86
        [IO.File]::WriteAllBytes($path,$bytes)
        if ((Get-ImageArchitecture $path) -ne 'x64') { throw 'x64 PE test failed' }
        $bytes[68] = 0x4C; $bytes[69] = 0x01
        [IO.File]::WriteAllBytes($path,$bytes)
        if ((Get-ImageArchitecture $path) -ne 'x86') { throw 'x86 PE test failed' }
        $bytes[60] = 255
        [IO.File]::WriteAllBytes($path,$bytes)
        if ((Get-ImageArchitecture $path) -ne 'invalid') { throw 'out of bounds PE test failed' }
        [IO.File]::WriteAllBytes($path,[byte[]]@(0,1,2))
        if ((Get-ImageArchitecture $path) -ne 'invalid') { throw 'truncated PE test failed' }
        $report = New-SafeReport
        if ($report -notmatch 'Signed x64 CoreADI candidates: \d+' -or $report -notmatch 'No DLL was loaded') { throw 'report format test failed' }
        Write-Output 'WatchBridge preflight: 5 smoke checks passed.'
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    }
}

if ($SelfTest) { Invoke-SelfTest; return }
if ($ReportOnly) { New-SafeReport; return }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object Windows.Forms.Form
$form.Text = 'WatchBridge - Diagnostico local'
$form.StartPosition = 'CenterScreen'
$form.Width = 860
$form.Height = 650
$form.MinimumSize = New-Object Drawing.Size(650,465)
$form.Font = New-Object Drawing.Font('Segoe UI',10)
$title = New-Object Windows.Forms.Label
$title.Text = 'Comprobar tu entorno Apple en Windows'
$title.Font = New-Object Drawing.Font('Segoe UI',16,[Drawing.FontStyle]::Bold)
$title.AutoSize = $true
$title.Location = New-Object Drawing.Point(16,14)
$subtitle = New-Object Windows.Forms.Label
$subtitle.Text = 'Solo lectura. Sin Apple ID, sin instalar nada, sin modificar el iPhone o el reloj.'
$subtitle.AutoSize = $true
$subtitle.Location = New-Object Drawing.Point(18,48)
$output = New-Object Windows.Forms.TextBox
$output.Multiline = $true
$output.ReadOnly = $true
$output.ScrollBars = 'Both'
$output.WordWrap = $false
$output.Font = New-Object Drawing.Font('Consolas',10)
$output.Location = New-Object Drawing.Point(18,84)
$output.Size = New-Object Drawing.Size(805,458)
$output.Anchor = [Windows.Forms.AnchorStyles]'Top,Bottom,Left,Right'
$output.Text = 'Pulsa Revisar Windows. Puede tardar unos segundos.'
$run = New-Object Windows.Forms.Button
$run.Text = 'Revisar Windows'
$run.Size = New-Object Drawing.Size(150,35)
$run.Location = New-Object Drawing.Point(18,557)
$run.Anchor = [Windows.Forms.AnchorStyles]'Bottom,Left'
$copy = New-Object Windows.Forms.Button
$copy.Text = 'Copiar informe'
$copy.Size = New-Object Drawing.Size(150,35)
$copy.Location = New-Object Drawing.Point(178,557)
$copy.Anchor = [Windows.Forms.AnchorStyles]'Bottom,Left'
$copy.Enabled = $false
$run.Add_Click({
    $run.Enabled = $false
    $copy.Enabled = $false
    $output.Text = 'Comprobando...'
    $form.Refresh()
    try { $output.Text = New-SafeReport; $copy.Enabled = $true }
    catch { $output.Text = 'No se pudo terminar la comprobacion. No se hicieron cambios.' }
    finally { $run.Enabled = $true }
})
$copy.Add_Click({
    try { [Windows.Forms.Clipboard]::SetText($output.Text) }
    catch { [void][Windows.Forms.MessageBox]::Show('Selecciona y copia el texto del informe manualmente.') }
})
$form.Controls.AddRange(@($title,$subtitle,$output,$run,$copy))
[void]$form.ShowDialog()
