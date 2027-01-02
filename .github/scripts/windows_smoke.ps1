param([Parameter(Mandatory)][ValidateSet('arm64','x64')][string] $Arch)

$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a disposable GitHub runner' }
$version = (Select-String pubspec.yaml -Pattern '^version: (\d+\.\d+\.\d+)\+').Matches[0].Groups[1].Value
$stem = "build/windows/Venera-V-$version-windows"
if ($Arch -eq 'arm64') { $stem += '-arm64' }
$root = Join-Path $env:RUNNER_TEMP 'Venera Smoke'
$upgrade = $env:GITHUB_EVENT_NAME -eq 'pull_request'
$baseline = 'build/upgrade-fixture/Venera-V-3.8.1-windows'
if ($Arch -eq 'arm64') { $baseline += '-arm64' }
$installed = Join-Path $root 'Installed'
$portable = Join-Path $root 'Portable'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{CF527932-D0D5-4323-A7A9-5759CA5E2898}_is1'
if ((Test-Path $root) -or (Test-Path $key)) { throw 'Expected a clean runner' }

function Test-FlutterStartup([string] $Directory, [string] $Expected = $Arch) {
    $exe = [IO.File]::ReadAllBytes("$Directory\venera-v.exe")
    $machine = [BitConverter]::ToUInt16($exe, [BitConverter]::ToInt32($exe, 60) + 4)
    if ($machine -ne @{x64=0x8664; arm64=0xaa64}[$Expected]) { throw "Expected $Expected executable" }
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
                Write-Host "PASS $Expected $Directory - first Flutter frame and responsive window ($($app.MainWindowTitle))"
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
$shortcuts = 'DesktopDirectory','Programs' | ForEach-Object {
    Join-Path ([Environment]::GetFolderPath($_)) 'Venera-V.lnk'
}
function Install-TestPackage([string] $Installer, [string] $Release, [string] $Cpu, [switch] $First) {
    # Only the first installation specifies /DIR. Upgrades must find the old directory.
    $options = $flags
    if ($First) { $options += " /DIR=`"$installed`"" }
    $setup = Start-Process -FilePath $Installer -ArgumentList $options -PassThru
    if (!$setup.WaitForExit(120000)) { throw "Setup did not exit: $Installer" }
    if ($setup.ExitCode -ne 0 -or (Get-ItemPropertyValue $key DisplayVersion) -ne $Release) {
        throw "Installation failed: $Installer ($($setup.ExitCode))"
    }
    if ($First) { Set-Content "$installed\user.txt" 'keep' }
    if ((Get-Content "$installed\user.txt") -ne 'keep' -or
        @(Get-ChildItem "$installed\unins*.dat").Count -ne 1 -or
        (Test-Path "$installed\portable-update.exe")) { throw 'Unexpected installation contents' }
    # The original 3.8.1 [Run] entry did not specify skipifsilent.
    if ($Release -eq '3.8.1') {
        Start-Sleep -Seconds 2
        Get-Process -Name venera-v -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -eq "$installed\venera-v.exe" } |
            ForEach-Object { $_.Kill(); $_.WaitForExit() }
    }
    Test-FlutterStartup $installed $Cpu
}
function Uninstall-TestPackage {
    $remove = Start-Process -FilePath "$installed\unins000.exe" -ArgumentList $flags -PassThru -Wait
    if ($remove.ExitCode -ne 0 -or (Test-Path $key) -or (Test-Path "$installed\venera-v.exe") -or
        (Get-Content "$installed\user.txt") -ne 'keep') { throw 'Uninstall or user file check failed' }
    foreach ($link in $shortcuts) {
        if (Test-Path -LiteralPath $link) { throw "Orphaned shortcut: $link" }
    }
    Write-Host 'PASS uninstall, registration, both shortcuts and user file retention'
}

Install-TestPackage "$stem-installer.exe" $version $Arch -First
foreach ($link in $shortcuts) {
    if (!(Test-Path -LiteralPath $link)) { throw "Missing default shortcut: $link" }
}
$installedExe = (Get-FileHash "$installed\venera-v.exe").Hash
$installedAot = (Get-FileHash "$installed\data\app.so").Hash
Uninstall-TestPackage

Expand-Archive -LiteralPath "$stem.zip" -DestinationPath $portable
if (!(Test-Path "$portable\portable-update.exe") -or (Test-Path "$portable\unins*.dat")) { throw 'Invalid portable ZIP' }
if ($installedExe -ne (Get-FileHash "$portable\venera-v.exe").Hash -or
    $installedAot -ne (Get-FileHash "$portable\data\app.so").Hash) { throw 'Installed version differs from portable payload' }
Test-FlutterStartup $portable

if ($upgrade) {
    # Pinned from the published v3.8.1 update.json, independent of future releases.
    $legacy = Join-Path $root 'Venera-V-3.8.1-windows'
    $hashes = @{
        '-installer.exe' = '1d2ba767f7109220effec8dbdc3cbf6836e8269b61ef4daebdb56d5230398e8a'
        '.zip' = '3ab894000db05bdd21f308db9661d01b50eeb3da0be69fb311d5ea963b11afcb'
    }
    foreach ($suffix in $hashes.Keys) {
        $url = "https://github.com/gallhall/venera-v/releases/download/v3.8.1/Venera-V-3.8.1-windows$suffix"
        Invoke-WebRequest $url -OutFile "$legacy$suffix" -MaximumRetryCount 2 -RetryIntervalSec 3
        if ((Get-FileHash "$legacy$suffix").Hash -ne $hashes[$suffix]) { throw "Bad 3.8.1 $suffix" }
    }
    $installed = Join-Path $root 'Previous install'
    Install-TestPackage "$legacy-installer.exe" '3.8.1' x64 -First
    $oldExe = (Get-FileHash "$installed\venera-v.exe").Hash
    $oldAot = (Get-FileHash "$installed\data\app.so").Hash
    Install-TestPackage "$stem-installer.exe" $version $Arch
    if ($installedExe -ne (Get-FileHash "$installed\venera-v.exe").Hash -or
        $installedAot -ne (Get-FileHash "$installed\data\app.so").Hash) { throw 'Upgrade payload mismatch' }
    Write-Host "PASS official x64 3.8.1 -> $Arch $version, directory, registry, hashes and user file"
    if ($Arch -eq 'arm64') {
        Install-TestPackage "$legacy-installer.exe" '3.8.1' x64
        if ($oldExe -ne (Get-FileHash "$installed\venera-v.exe").Hash -or
            $oldAot -ne (Get-FileHash "$installed\data\app.so").Hash) { throw 'x64 restore mismatch' }
        Write-Host "PASS ARM64 $version -> official x64 3.8.1"
        Uninstall-TestPackage
        $installed = Join-Path $root 'Native ARM upgrade'
        Install-TestPackage "$baseline-installer.exe" '3.8.1' arm64 -First
        Install-TestPackage "$stem-installer.exe" $version arm64
        Write-Host "PASS native ARM64 3.8.1 fixture -> $version"
    }
    Uninstall-TestPackage

    $original = Join-Path $root 'Official portable'
    Expand-Archive -LiteralPath "$legacy.zip" -DestinationPath $original
    Test-FlutterStartup $original x64
    $before = Join-Path $root (Split-Path $baseline -Leaf)
    $after = Join-Path $root (Split-Path $stem -Leaf)
    Expand-Archive -LiteralPath "$baseline.zip" -DestinationPath $before
    if ($Arch -eq 'x64') {
        # Invoke the actual released updater from the instrumented Flutter fixture.
        Copy-Item "$original\portable-update.exe" "$before\portable-update.exe" -Force
    }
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
        Write-Host "PASS $Arch portable auto-update 3.8.1 -> $version, rename, restart, file hashes and user data"
    } finally {
        if (!$newApp.HasExited) { $newApp.Kill(); $newApp.WaitForExit() }
    }
}
