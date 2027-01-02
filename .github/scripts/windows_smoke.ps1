param([Parameter(Mandatory)][ValidateSet('arm64','x64')][string] $Arch)

$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a disposable GitHub runner' }
$version = (Select-String pubspec.yaml -Pattern '^version: (\d+\.\d+\.\d+)\+').Matches[0].Groups[1].Value
$stem = "build/windows/Venera-V-$version-windows"
if ($Arch -eq 'arm64') { $stem += '-arm64' }
$root = Join-Path $env:RUNNER_TEMP 'Venera Smoke'
$upgrade = $Arch -eq 'arm64' -and $env:GITHUB_EVENT_NAME -eq 'pull_request'
$baseline = 'build/upgrade-fixture/Venera-V-3.8.0-windows-arm64'
$installed = Join-Path $root 'Installed'
$portable = Join-Path $root 'Portable'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{CF527932-D0D5-4323-A7A9-5759CA5E2898}_is1'
if ((Test-Path $root) -or (Test-Path $key)) { throw 'Expected a clean runner' }

function Test-FlutterStartup([string] $Directory) {
    # The existing 3.8.1 runner acknowledges waitUntilFirstFrameRasterized.
    $stage = Join-Path $Directory ('.venera-update-' + [guid]::NewGuid().ToString('N').Substring(0,16))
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
        Remove-Item -LiteralPath "$stage\first-frame" -ErrorAction SilentlyContinue
        [IO.Directory]::Delete($stage)
    }
}

$flags = '/VERYSILENT /CURRENTUSER /SUPPRESSMSGBOXES /NORESTART'
if ($upgrade) {
    $old = Start-Process -FilePath "$baseline-installer.exe" -ArgumentList "$flags /DIR=`"$installed`"" -PassThru -Wait
    if ($old.ExitCode -ne 0 -or (Get-ItemPropertyValue $key DisplayVersion) -ne '3.8.0') { throw 'Baseline installation failed' }
    Test-FlutterStartup $installed
    Set-Content "$installed\user.txt" 'keep'
    # Omit /DIR during upgrade to exercise Inno's previous-directory lookup.
    $options = $flags
} else {
    $options = "$flags /DIR=`"$installed`""
}
$setup = Start-Process -FilePath "$stem-installer.exe" -ArgumentList $options -PassThru -Wait
if ($setup.ExitCode -ne 0 -or (Get-ItemPropertyValue $key DisplayVersion) -ne $version) { throw 'Installation failed' }
if ($upgrade) {
    if ((Get-Content "$installed\user.txt") -ne 'keep' -or
        @(Get-ChildItem "$installed\unins*.dat").Count -ne 1) { throw 'Upgrade lost data or duplicated the uninstaller' }
    Write-Host "PASS ARM64 Inno upgrade 3.8.0 -> $version, previous directory and registration"
}
if (Test-Path "$installed\portable-update.exe") { throw 'Portable helper in installed app' }
$shortcuts = 'DesktopDirectory','Programs' | ForEach-Object {
    Join-Path ([Environment]::GetFolderPath($_)) 'Venera-V.lnk'
}
foreach ($link in $shortcuts) {
    if (!(Test-Path -LiteralPath $link)) { throw "Missing default shortcut: $link" }
}
Test-FlutterStartup $installed
$installedExe = (Get-FileHash "$installed\venera-v.exe").Hash
$installedAot = (Get-FileHash "$installed\data\app.so").Hash
if (!$upgrade) { Set-Content "$installed\user.txt" 'keep' }
$remove = Start-Process -FilePath "$installed\unins000.exe" -ArgumentList $flags -PassThru -Wait
if ($remove.ExitCode -ne 0 -or (Test-Path $key) -or (Test-Path "$installed\venera-v.exe") -or
    (Get-Content "$installed\user.txt") -ne 'keep') { throw 'Uninstall or user file check failed' }
foreach ($link in $shortcuts) {
    if (Test-Path -LiteralPath $link) { throw "Orphaned shortcut: $link" }
}
Write-Host 'PASS uninstall, registration, both shortcuts and user file retention'

Expand-Archive -LiteralPath "$stem.zip" -DestinationPath $portable
if (!(Test-Path "$portable\portable-update.exe") -or (Test-Path "$portable\unins*.dat")) { throw 'Invalid portable ZIP' }
if ($installedExe -ne (Get-FileHash "$portable\venera-v.exe").Hash -or
    $installedAot -ne (Get-FileHash "$portable\data\app.so").Hash) { throw 'Installed version differs from portable payload' }
Test-FlutterStartup $portable

if ($upgrade) {
    $before = Join-Path $root (Split-Path $baseline -Leaf)
    $after = Join-Path $root (Split-Path $stem -Leaf)
    Expand-Archive -LiteralPath "$baseline.zip" -DestinationPath $before
    Set-Content "$before\user.txt" 'keep'
    $zip = (Resolve-Path "$stem.zip").Path
    $oldApp = Start-Process -FilePath "$before\venera-v.exe" -WorkingDirectory $before -PassThru -Environment @{
        VENERA_TEST_ZIP = $zip
        VENERA_TEST_DIGEST = (Get-FileHash $zip).Hash.ToLowerInvariant()
        VENERA_TEST_VERSION = $version
    }
    if (!$oldApp.WaitForExit(150000) -or $oldApp.ExitCode -ne 0) { throw 'Portable update handoff failed' }
    # The shipped helper removes staging only after the new app's first frame.
    $deadline = [DateTime]::UtcNow.AddSeconds(120)
    do {
        Start-Sleep -Seconds 1
        $newApp = Get-Process -Name venera-v -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -eq "$after\venera-v.exe" }
        if ($newApp -and $newApp.MainWindowHandle -ne [IntPtr]::Zero -and $newApp.Responding -and
            !(Test-Path "$after\.venera-update-*")) { break }
        if ([DateTime]::UtcNow -gt $deadline) { throw 'No confirmed automatic restart after portable update' }
    } while ($true)
    try {
        if ((Test-Path $before) -or (Test-Path $key) -or (Get-Content "$after\user.txt") -ne 'keep') {
            throw 'Unexpected portable directory, registration or user data'
        }
        foreach ($name in 'venera-v.exe','data\app.so','portable-update.exe') {
            if ((Get-FileHash "$after\$name").Hash -ne (Get-FileHash "$portable\$name").Hash) {
                throw "Wrong updated file: $name"
            }
        }
        Write-Host "PASS ARM64 portable auto-update 3.8.0 -> $version, rename, restart, file hashes and user data"
    } finally {
        if (!$newApp.HasExited) { $newApp.Kill(); $newApp.WaitForExit() }
    }
}
