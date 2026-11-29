<#
.SYNOPSIS
    Restores or validates android/app/google-services.json using the CI secret.

.DESCRIPTION
    The Firebase Android client config is deliberately untracked (see .gitignore
    and commit 27f2477). CI writes it from the FIREBASE_GOOGLE_SERVICES_JSON_BASE64
    repository secret before building; this script does the same for local builds.

    Source precedence:
      1. -Base64
      2. the FIREBASE_GOOGLE_SERVICES_JSON_BASE64 environment variable
      3. FIREBASE_GOOGLE_SERVICES_JSON_BASE64=... in the git-ignored .env.local

    With a secret available the destination is always checked: an identical file is
    left alone, a missing/placeholder/stale/wrong-project file is rewritten
    atomically. Without a secret the existing file is validated instead, and a
    placeholder, wrong project or corrupt file fails. -RequireReal is the build
    mode: it replaces a stale config even without -Force.

    Every success path returns to the caller (it does not call exit), so a build
    script that invokes this keeps running. Failures throw.

.PARAMETER Base64
    Base64 of the google-services.json bytes. Prefer the environment variable or
    .env.local so the value does not end up in shell history.

.PARAMETER Force
    Overwrite an existing file even when it differs from the supplied secret and
    -RequireReal was not passed.

.PARAMETER RequireReal
    Build mode. A placeholder, wrong project, corrupt or missing config throws; a
    file that differs from the supplied secret is replaced without -Force.

.PARAMETER ExpectedProjectId
    Firebase project the config must belong to. Defaults to the
    SLNEWS_FIREBASE_PROJECT_ID environment variable, then 'slnews-prod'. Pass an
    empty string to skip the project check.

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
    [switch] $RequireReal,
    [switch] $LockHeld,
    [string] $ExpectedProjectId,
    [string] $Path = 'android/app/google-services.json'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$target = Join-Path $projectRoot $Path
$relative = $Path -replace '\\', '/'

function Fail([string] $message) {
    Write-Host $message -ForegroundColor Red
    throw $message
}

function Get-AppId {
    $gradleFile = Join-Path $projectRoot 'android/app/build.gradle.kts'
    if (-not (Test-Path $gradleFile)) { return $null }
    $match = Select-String -Path $gradleFile -Pattern 'applicationId\s*=\s*"([^"]+)"' | Select-Object -First 1
    if ($match) { return $match.Matches[0].Groups[1].Value }
    return $null
}

function Select-Client($config, [string] $appId) {
    $clients = @($config.client)
    if (-not $appId) { return $clients[0] }
    foreach ($client in $clients) {
        $packageName = $client.client_info.android_client_info.package_name
        if ($packageName -eq $appId) { return $client }
    }
    $found = ($clients | ForEach-Object { $_.client_info.android_client_info.package_name }) -join ', '
    Fail "No client entry for applicationId '$appId' in the config (found: $found)."
}

function Assert-Config($config, [string] $appId, [string] $expectedProjectId) {
    if (-not $config.project_info -or -not $config.project_info.project_id) {
        Fail 'The config has no project_info.project_id: this does not look like google-services.json.'
    }
    $projectId = $config.project_info.project_id
    if ($projectId -eq 'slnews-placeholder') {
        Fail 'That value is the placeholder config, not the real Firebase project. Use the FIREBASE_GOOGLE_SERVICES_JSON_BASE64 repository secret.'
    }
    if ($expectedProjectId -and $projectId -ne $expectedProjectId) {
        Fail "Wrong Firebase project: the config is for '$projectId' but this build expects '$expectedProjectId'."
    }
    if (-not $config.client -or @($config.client).Count -lt 1) {
        Fail 'The config has no client entries: this does not look like google-services.json.'
    }
    $client = Select-Client $config $appId
    $packageName = $client.client_info.android_client_info.package_name
    if ($appId -and $packageName -ne $appId) {
        Fail "Package mismatch: the config is for '$packageName' but the app's applicationId is '$appId'."
    }
    return $client
}

function Get-BytesHash([byte[]] $data) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToBase64String($sha.ComputeHash($data)) }
    finally { $sha.Dispose() }
}

function Get-BuildLockPath([string] $checkout) {
    # A stable hash: String.GetHashCode() is randomised per process in .NET, so it
    # cannot identify the same checkout across two build processes.
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($checkout.ToLowerInvariant())) }
    finally { $sha.Dispose() }
    $hex = ([BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
    return Join-Path ([IO.Path]::GetTempPath()) ('slnews-build-' + $hex.Substring(0, 16) + '.lock')
}

function Lock-Build([string] $checkout, [int] $timeoutMinutes = 15) {
    $path = Get-BuildLockPath $checkout
    $deadline = (Get-Date).AddMinutes($timeoutMinutes)
    while ($true) {
        try { return [IO.File]::Open($path, 'OpenOrCreate', 'ReadWrite', 'None') }
        catch [System.IO.IOException] {
            if ((Get-Date) -gt $deadline) { throw "Timed out waiting for another build in this checkout (lock: $path)." }
            Start-Sleep -Seconds 2
        }
    }
}

function Write-FileAtomic([string] $destination, [byte[]] $data) {
    $directory = Split-Path -Parent $destination
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    $temp = Join-Path $directory ('.gs-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllBytes($temp, $data)
        if (Test-Path $destination) {
            # Same-directory replace is atomic on NTFS; a failed replace leaves the
            # previous file untouched, which is why there is no delete-then-move
            # fallback here.
            [IO.File]::Replace($temp, $destination, $null)
        } else {
            Move-Item -LiteralPath $temp -Destination $destination
        }
    }
    finally {
        if (Test-Path $temp) { Remove-Item $temp -Force -ErrorAction SilentlyContinue }
    }
}

$appId = Get-AppId
# An omitted -ExpectedProjectId takes the environment/default; an explicitly
# empty string means "skip the project check".
if (-not $PSBoundParameters.ContainsKey('ExpectedProjectId')) {
    $ExpectedProjectId = $env:SLNEWS_FIREBASE_PROJECT_ID
    if (-not $ExpectedProjectId) { $ExpectedProjectId = 'slnews-prod' }
}

# --- resolve the secret ----------------------------------------------------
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
    if (-not (Test-Path $target)) {
        Fail @"
No Firebase config source found and $relative does not exist.

Provide it one of these ways:
  * set FIREBASE_GOOGLE_SERVICES_JSON_BASE64 in the environment
  * add FIREBASE_GOOGLE_SERVICES_JSON_BASE64=... to the git-ignored .env.local
  * pass -Base64 <value>
  * download $relative from the Firebase console (Project settings > Your apps > Android)
"@
    }
    $existing = $null
    try { $existing = Get-Content $target -Raw | ConvertFrom-Json }
    catch { Fail "$relative is not valid JSON; delete it or restore it from the secret." }
    $client = Assert-Config $existing $appId $ExpectedProjectId
    $packageName = $client.client_info.android_client_info.package_name
    Write-Host "$relative validated (project $($existing.project_info.project_id), package $packageName)." -ForegroundColor Green
    return
}

# --- decode and validate the supplied secret ------------------------------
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

$client = Assert-Config $config $appId $ExpectedProjectId
$configPackage = $client.client_info.android_client_info.package_name

# --- converge the destination on the secret -------------------------------
# A standalone restore takes the same lock builds hold, so it cannot replace the
# config between a build's validation and Gradle reading it. A build that already
# holds the lock passes -LockHeld instead of deadlocking on itself.
$restoreLock = $null
if (-not $LockHeld) { $restoreLock = Lock-Build $projectRoot }
try {
    if (Test-Path $target) {
        $existingBytes = [IO.File]::ReadAllBytes($target)
        if ((Get-BytesHash $existingBytes) -eq (Get-BytesHash $bytes)) {
            Write-Host "$relative already matches the supplied secret (project $($config.project_info.project_id), package $configPackage)." -ForegroundColor Green
            return
        }
        if (-not $Force -and -not $RequireReal) {
            Write-Host "$relative exists but differs from the supplied secret; leaving it untouched (use -Force to replace)." -ForegroundColor Yellow
            return
        }
        Write-Host 'Replacing the existing Firebase config (placeholder, stale, wrong project or forced).' -ForegroundColor Yellow
    }

    Write-FileAtomic $target $bytes

    $maskedAppId = $client.client_info.mobilesdk_app_id -replace ':\d+:', ':<project-number>:'
    Write-Host "Restored $relative" -ForegroundColor Green
    Write-Host "  project : $($config.project_info.project_id)"
    Write-Host "  package : $configPackage"
    Write-Host "  app id  : $maskedAppId"
    return
}
finally {
    if ($restoreLock) { $restoreLock.Dispose() }
}
