<#
.SYNOPSIS
    Restores android/app/google-services.json from the base64 secret CI uses.

.DESCRIPTION
    The Firebase Android client config is deliberately untracked (see .gitignore
    and commit 27f2477). CI writes it from the FIREBASE_GOOGLE_SERVICES_JSON_BASE64
    repository secret before building; this script does the same for local builds
    so `scripts/build_apk.ps1` and `scripts/build_aab.ps1` do not need a manual
    download from the Firebase console.

    Source precedence:
      1. -Base64
      2. the FIREBASE_GOOGLE_SERVICES_JSON_BASE64 environment variable
      3. FIREBASE_GOOGLE_SERVICES_JSON_BASE64=... in the git-ignored .env.local

    An existing file is left untouched unless -Force is passed. The API key is
    never printed: only the project id, package name and a masked app id are.

.PARAMETER Base64
    Base64 of the google-services.json bytes. Prefer the environment variable or
    .env.local so the value does not end up in shell history.

.PARAMETER Force
    Overwrite an existing android/app/google-services.json.

.PARAMETER Path
    Destination, relative to the repository root. Defaults to
    android/app/google-services.json.

.EXAMPLE
    powershell -NoProfile -File scripts/restore_google_services.ps1

.EXAMPLE
    $env:FIREBASE_GOOGLE_SERVICES_JSON_BASE64 = (Get-Clipboard -Raw)
    powershell -NoProfile -File scripts/restore_google_services.ps1 -Force

.NOTES
    Runs on Windows PowerShell 5.1 and PowerShell 7.
#>
[CmdletBinding()]
param(
    [string] $Base64,
    [switch] $Force,
    [string] $Path = 'android/app/google-services.json'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$target = Join-Path $projectRoot $Path
$relative = $Path -replace '\\', '/'

function Fail([string] $message) {
    Write-Host $message -ForegroundColor Red
    exit 1
}

if ((Test-Path $target) -and -not $Force) {
    $existing = $null
    try { $existing = Get-Content $target -Raw | ConvertFrom-Json } catch { }
    if ($existing -and $existing.project_info.project_id -eq 'slnews-placeholder') {
        Write-Host "$relative exists but is the non-secret placeholder: push notifications will not work." -ForegroundColor Yellow
        Write-Host 'Re-run with -Force and FIREBASE_GOOGLE_SERVICES_JSON_BASE64 set to restore the real config.' -ForegroundColor Yellow
        exit 0
    }
    Write-Host "$relative already present; leaving it untouched (use -Force to overwrite)."
    exit 0
}

if (-not $Base64) { $Base64 = $env:FIREBASE_GOOGLE_SERVICES_JSON_BASE64 }
if (-not $Base64) {
    $envFile = Join-Path $projectRoot '.env.local'
    if (Test-Path $envFile) {
        foreach ($line in Get-Content $envFile) {
            if ($line -match '^\s*FIREBASE_GOOGLE_SERVICES_JSON_BASE64\s*=\s*"?([^"\r\n]*)"?\s*$') {
                $Base64 = $Matches[1].Trim()
                break
            }
        }
    }
}

if (-not $Base64) {
    Fail @"
No Firebase config source found.

Provide it one of these ways:
  * set FIREBASE_GOOGLE_SERVICES_JSON_BASE64 in the environment
  * add FIREBASE_GOOGLE_SERVICES_JSON_BASE64=... to the git-ignored .env.local
  * pass -Base64 <value>
  * download $relative from the Firebase console (Project settings > Your apps > Android)
"@
}

$Base64 = $Base64 -replace '\s', ''
try { $decoded = [Convert]::FromBase64String($Base64) }
catch { Fail 'FIREBASE_GOOGLE_SERVICES_JSON_BASE64 is not valid base64.' }

# Normalise encoding. The canonical secret is base64 of the UTF-8 file Firebase
# downloads, but base64 of a PowerShell-redirected (UTF-16) copy is a common
# mistake and would make the Gradle plugin reject the file, so convert it.
$wasUtf16 = $false
if ($decoded.Length -ge 2 -and $decoded[0] -eq 0xFF -and $decoded[1] -eq 0xFE) {
    $json = [Text.Encoding]::Unicode.GetString($decoded, 2, $decoded.Length - 2)
    $wasUtf16 = $true
} elseif ($decoded.Length -ge 2 -and $decoded[0] -eq 0xFE -and $decoded[1] -eq 0xFF) {
    $json = [Text.Encoding]::BigEndianUnicode.GetString($decoded, 2, $decoded.Length - 2)
    $wasUtf16 = $true
} elseif ($decoded.Length -ge 3 -and $decoded[0] -eq 0xEF -and $decoded[1] -eq 0xBB -and $decoded[2] -eq 0xBF) {
    $json = [Text.Encoding]::UTF8.GetString($decoded, 3, $decoded.Length - 3)
} else {
    $json = [Text.Encoding]::UTF8.GetString($decoded)
}
$bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($json)
if ($wasUtf16) {
    Write-Warning 'The decoded config was UTF-16 (PowerShell redirection); re-encoded it as UTF-8.'
}

try { $config = $json | ConvertFrom-Json }
catch { Fail 'The decoded Firebase config is not valid JSON.' }

if (-not $config.project_info -or -not $config.project_info.project_id) {
    Fail 'The decoded JSON has no project_info.project_id: this does not look like google-services.json.'
}
if ($config.project_info.project_id -eq 'slnews-placeholder') {
    Fail 'That value is the placeholder config, not the real Firebase project. Use the FIREBASE_GOOGLE_SERVICES_JSON_BASE64 repository secret.'
}
if (-not $config.client -or $config.client.Count -lt 1) {
    Fail 'The decoded JSON has no client entries: this does not look like google-services.json.'
}

$configPackage = $config.client[0].client_info.android_client_info.package_name
$gradleFile = Join-Path $projectRoot 'android/app/build.gradle.kts'
$appId = $null
if (Test-Path $gradleFile) {
    $match = Select-String -Path $gradleFile -Pattern 'applicationId\s*=\s*"([^"]+)"' | Select-Object -First 1
    if ($match) { $appId = $match.Matches[0].Groups[1].Value }
}
if ($appId -and $configPackage -ne $appId) {
    Fail "Package mismatch: the config is for '$configPackage' but the app's applicationId is '$appId'."
}

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
[IO.File]::WriteAllBytes($target, $bytes)

$maskedAppId = $config.client[0].client_info.mobilesdk_app_id -replace ':\d+:', ':<project-number>:'
Write-Host "Restored $relative" -ForegroundColor Green
Write-Host "  project : $($config.project_info.project_id)"
Write-Host "  package : $configPackage"
Write-Host "  app id  : $maskedAppId"
exit 0
