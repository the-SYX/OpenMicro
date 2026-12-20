[CmdletBinding()]
param(
    # Optional: the stock Codex Micro never takes OpenMicro firmware, so
    # OpenMicro Windows ships without it unless an image is given.
    [string] $FirmwareBin,

    [string] $OutputDir = "dist",

    [ValidateSet("aarch64-pc-windows-msvc", "x86_64-pc-windows-msvc")]
    [string] $Target
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$scriptDir = Split-Path -Parent $PSCommandPath
$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $scriptDir ".."))
$appRoot = Join-Path $repoRoot "app"
$firmwarePath = if ($FirmwareBin) { [System.IO.Path]::GetFullPath($FirmwareBin) } else { $null }
$outputPath = if ([System.IO.Path]::IsPathRooted($OutputDir)) {
    [System.IO.Path]::GetFullPath($OutputDir)
} else {
    [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
}

if ($firmwarePath -and -not (Test-Path -LiteralPath $firmwarePath -PathType Leaf)) {
    throw "Firmware image does not exist: $firmwarePath"
}

if (-not $Target) {
    $hostLine = rustc -vV | Select-String '^host: (.+)$'
    if (-not $hostLine) {
        throw "Cannot determine the active Rust host target"
    }
    $Target = $hostLine.Matches[0].Groups[1].Value
}
if ($Target -notin @("aarch64-pc-windows-msvc", "x86_64-pc-windows-msvc")) {
    throw "Unsupported Windows target: $Target"
}

$appMetadata = cargo metadata --manifest-path (Join-Path $appRoot "Cargo.toml") --locked --no-deps --format-version 1 | ConvertFrom-Json
$appPackage = $appMetadata.packages | Where-Object name -EQ "openmicro-app" | Select-Object -First 1
if (-not $appPackage) {
    throw "Cannot determine the OpenMicro app version"
}
$appVersion = $appPackage.version

if ($firmwarePath) {
    $firmwareMetadata = cargo metadata --manifest-path (Join-Path $repoRoot "fw\Cargo.toml") --locked --no-deps --format-version 1 | ConvertFrom-Json
    $firmwarePackage = $firmwareMetadata.packages | Where-Object name -EQ "openmicro-fw" | Select-Object -First 1
    if (-not $firmwarePackage) {
        throw "Cannot determine the OpenMicro firmware version"
    }
    $firmwareVersion = $firmwarePackage.version
}
$architecture = if ($Target.StartsWith("aarch64-")) { "aarch64" } else { "x86_64" }
$packageName = "OpenMicro-Windows-$appVersion-$architecture"
$stageRoot = Join-Path $outputPath $packageName
$archivePath = Join-Path $outputPath "$packageName.zip"

Push-Location $appRoot
try {
    $previousRustFlags = $env:RUSTFLAGS
    $env:RUSTFLAGS = if ($previousRustFlags) {
        "$previousRustFlags -C target-feature=+crt-static"
    } else {
        "-C target-feature=+crt-static"
    }
    cargo build --release --locked --target $Target --bin openmicro-app
    if ($LASTEXITCODE -ne 0) {
        throw "The Windows release build failed"
    }
} finally {
    $env:RUSTFLAGS = $previousRustFlags
    Pop-Location
}

$builtExecutable = Join-Path $appRoot "target\$Target\release\openmicro-app.exe"
if (-not (Test-Path -LiteralPath $builtExecutable -PathType Leaf)) {
    throw "Release executable was not produced: $builtExecutable"
}

New-Item -ItemType Directory -Force -Path $outputPath | Out-Null
if (Test-Path -LiteralPath $stageRoot) {
    $resolvedStage = [System.IO.Path]::GetFullPath($stageRoot)
    if (-not $resolvedStage.StartsWith($outputPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to replace a staging directory outside the output directory"
    }
    Remove-Item -LiteralPath $resolvedStage -Recurse -Force
}
if (Test-Path -LiteralPath $archivePath) {
    Remove-Item -LiteralPath $archivePath -Force
}

$licensesDir = Join-Path $stageRoot "licenses"
New-Item -ItemType Directory -Force -Path $licensesDir | Out-Null
Copy-Item -LiteralPath $builtExecutable -Destination (Join-Path $stageRoot "OpenMicro.exe")
Copy-Item -LiteralPath (Join-Path $repoRoot "LICENSE") -Destination (Join-Path $licensesDir "OpenMicro-LICENSE.txt")
Copy-Item -LiteralPath (Join-Path $appRoot "resources\simple-icons.LICENSE.md") -Destination (Join-Path $licensesDir "SimpleIcons-LICENSE.md")

if ($firmwarePath) {
    $firmwareDir = Join-Path $stageRoot "firmware"
    New-Item -ItemType Directory -Force -Path $firmwareDir | Out-Null
    Copy-Item -LiteralPath $firmwarePath -Destination (Join-Path $firmwareDir "openmicro-fw.bin")
    $firmwareHash = (Get-FileHash -LiteralPath $firmwarePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $firmwareManifest = [ordered]@{
        version = $firmwareVersion
        sha256 = $firmwareHash
    } | ConvertTo-Json
    Set-Content -LiteralPath (Join-Path $firmwareDir "manifest.json") -Value $firmwareManifest -Encoding utf8NoBOM
}

$readme = @"
OpenMicro Windows $appVersion ($architecture)

Companion app for the Work Louder Codex Micro on its stock firmware.

1. Extract this entire folder before running the app.
2. Run OpenMicro.exe. If Windows SmartScreen warns about an unknown
   publisher (this build is unsigned), choose More info > Run anyway.
3. Turn the pad on (USB or Bluetooth); the tray icon shows it connected.

Settings: %APPDATA%\OpenMicro Windows\config.json
Pad log:  %LOCALAPPDATA%\OpenMicro Windows\Logs\pad-status.log

This build never checks for or installs upstream OpenMicro updates, and it
never sends firmware to the stock pad.
"@
Set-Content -LiteralPath (Join-Path $stageRoot "README-Windows.txt") -Value $readme -Encoding utf8NoBOM

Compress-Archive -LiteralPath $stageRoot -DestinationPath $archivePath -CompressionLevel Optimal
if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
    throw "Windows package was not created"
}

Write-Output $archivePath
