param([Parameter(Mandatory)][ValidateSet('arm64','x64')][string] $Arch)

$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a disposable GitHub runner' }
$version = (Select-String pubspec.yaml -Pattern '^version: (\d+\.\d+\.\d+)\+').Matches[0].Groups[1].Value
$stem = "build/windows/Venera-V-$version-windows"
if ($Arch -eq 'arm64') { $stem += '-arm64' }
$root = Join-Path $env:RUNNER_TEMP 'Venera Smoke'
$installed = Join-Path $root 'Installed'
$portable = Join-Path $root 'Portable'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{CF527932-D0D5-4323-A7A9-5759CA5E2898}_is1'
if ((Test-Path $root) -or (Test-Path $key)) { throw 'Expected a clean runner' }

function Test-FlutterStartup([string] $Directory) {
    # The existing 3.8.1 runner acknowledges waitUntilFirstFrameRasterized.
    $stage = Join-Path $Directory '.venera-update-0000000000000001'
    New-Item -Type Directory -Path $stage | Out-Null
    $app = Start-Process -FilePath "$Directory\venera-v.exe" -WorkingDirectory $Directory -PassThru `
        -Environment @{ VENERA_UPDATE_STAGE = (Split-Path $stage -Leaf) }
    try {
        for ($i = 0; $i -lt 90; $i++) {
            Start-Sleep -Seconds 1
            $app.Refresh()
            if ($app.HasExited) { throw "Early exit in $Directory ($($app.ExitCode))" }
            if ((Test-Path "$stage\first-frame") -and $app.MainWindowHandle -ne [IntPtr]::Zero -and $app.Responding) {
                Start-Sleep -Seconds 6
                $app.Refresh()
                if ($app.HasExited -or $app.MainWindowHandle -eq [IntPtr]::Zero -or !$app.Responding) { throw 'Window stopped responding' }
                Write-Host "PASS $Arch $Directory - first Flutter frame and responsive window ($($app.MainWindowTitle))"
                return
            }
        }
        throw "No rendered Flutter window in $Directory"
    } finally {
        if (!$app.HasExited) { $app.Kill(); $app.WaitForExit() }
    }
}

$flags = '/VERYSILENT /CURRENTUSER /SUPPRESSMSGBOXES /NORESTART'
$setup = Start-Process -FilePath "$stem-installer.exe" -ArgumentList "$flags /DIR=`"$installed`"" -PassThru -Wait
if ($setup.ExitCode -ne 0 -or (Get-ItemPropertyValue $key DisplayVersion) -ne $version) { throw 'Installation failed' }
if (Test-Path "$installed\portable-update.exe") { throw 'Portable helper in installed app' }
$shortcuts = 'DesktopDirectory','Programs' | ForEach-Object {
    Join-Path ([Environment]::GetFolderPath($_)) 'Venera-V.lnk'
}
foreach ($link in $shortcuts) {
    if (!(Test-Path -LiteralPath $link)) { throw "Missing default shortcut: $link" }
}
Test-FlutterStartup $installed
Set-Content "$installed\user.txt" 'keep'
$remove = Start-Process -FilePath "$installed\unins000.exe" -ArgumentList $flags -PassThru -Wait
if ($remove.ExitCode -ne 0 -or (Test-Path $key) -or (Test-Path "$installed\venera-v.exe") -or
    (Get-Content "$installed\user.txt") -ne 'keep') { throw 'Uninstall or user file check failed' }
foreach ($link in $shortcuts) {
    if (Test-Path -LiteralPath $link) { throw "Orphaned shortcut: $link" }
}
Write-Host 'PASS uninstall, registration, both shortcuts and user file retention'

Expand-Archive -LiteralPath "$stem.zip" -DestinationPath $portable
if (!(Test-Path "$portable\portable-update.exe") -or (Test-Path "$portable\unins*.dat")) { throw 'Invalid portable ZIP' }
Test-FlutterStartup $portable
