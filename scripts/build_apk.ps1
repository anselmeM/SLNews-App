<#
.SYNOPSIS
    Builds a release APK for SLNews and copies it to build/dist with a checksum.

.DESCRIPTION
    Resolves the Flutter SDK (PATH, then the well-known local install), runs the
    quality gates, builds the release APK and reports the artefact path, size and
    SHA-256. Exits non-zero on the first failure so CI can rely on it.

.PARAMETER SplitPerAbi
    Emit one APK per ABI (~15 MB each) instead of a single fat APK (~43 MB).

.PARAMETER SkipTests
    Skip `flutter analyze` and `flutter test` (not recommended).

.PARAMETER OutDir
    Output directory for the copied artefact. Defaults to build/dist.

.PARAMETER DartDefine
    Extra `--dart-define` values as NAME=value strings. Ambient environment
    variables and a git-ignored .env.local are read automatically for
    SLNEWS_API_URL, S LNEWS_API_KEY, SLNEWS_API_PAGE_SIZE and
    CLERK_PUBLISHABLE_KEY; values passed here win.

.EXAMPLE
    powershell -NoProfile -File scripts/build_apk.ps1
    powershell -NoProfile -File scripts/build_apk.ps1 -SplitPerAbi -OutDir dist
    powershell -NoProfile -File scripts/build_apk.ps1 -DartDefine 'SLNEWS_API_KEY=abc123'

.NOTES
    Runs on Windows PowerShell 5.1 as well as PowerShell 7, so `powershell -File`
    and `pwsh -File` both work.
#>
[CmdletBinding()]
param(
    [switch] $SplitPerAbi,
    [switch] $Aab,
    [switch] $SkipTests,
    [string] $OutDir = 'build/dist',
    [string[]] $DartDefine = @()
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

function Get-BuildLockPath([string] $checkout) {
    # Stable across processes; String.GetHashCode() is randomised per process.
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

Push-Location $projectRoot
try {
    # Serialize restore+build so two builds in one checkout cannot swap
    # android/app/google-services.json under each other before Gradle reads it.
    # The lock name hashes the checkout path; String.GetHashCode() is randomised
    # per process and would give concurrent builds different locks.
    $buildLock = Lock-Build $projectRoot

    # --- Resolve the Flutter SDK -------------------------------------------------
    # No `?.` here: this must also parse under Windows PowerShell 5.1, which is
    # what a stock Windows box has (PowerShell 7 is not installed by default).
    $flutterCommand = Get-Command flutter -ErrorAction SilentlyContinue
    $flutter = if ($flutterCommand) { $flutterCommand.Source } else { $null }
    if (-not $flutter) {
        $candidates = @(
            'C:\Users\amotc\flutter\flutter\bin\flutter.bat',
            "$env:LOCALAPPDATA\flutter\bin\flutter.bat",
            'C:\src\flutter\bin\flutter.bat'
        )
        $flutter = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    }
    if (-not $flutter) {
        throw 'Flutter SDK not found. Add flutter to PATH or set FLUTTER_ROOT.'
    }

    Write-Host "SLNews release build" -ForegroundColor Cyan
    Write-Host "  project : $projectRoot"
    Write-Host "  flutter : $flutter"

    if (-not (Test-Path 'android/key.properties')) {
        Write-Warning 'android/key.properties not found - the release APK will be signed with the debug key.'
        # Gradle requires an explicit opt-in for debug-signed release builds.
        $env:SLNEWS_ALLOW_DEBUG_SIGNED_RELEASE = 'true'
    }

    # --- Compile-time configuration ----------------------------------------------
    # Secrets are never committed: they come from -DartDefine, from the ambient
    # environment, or from the git-ignored .env.local. Only the names are printed.
    $defines = @{}
    $envFile = Join-Path $projectRoot '.env.local'
    if (Test-Path $envFile) {
        foreach ($line in Get-Content $envFile) {
            if ($line -match '^\s*([A-Z_][A-Z0-9_]*)\s*=\s*"?([^"\r\n]*)"?\s*$') {
                $defines[$Matches[1]] = $Matches[2].Trim()
            }
        }
    }
    # The Firebase client config is build input, not a --dart-define: decoding it
    # into the APK would embed the whole JSON, and restore_google_services.ps1
    # already consumes it from .env.local.
    foreach ($name in @('SLNEWS_API_URL', 'SLNEWS_API_KEY', 'SLNEWS_API_PAGE_SIZE', 'CLERK_PUBLISHABLE_KEY', 'SENTRY_DSN', 'SENTRY_ENV', 'THESPORTSDB_ENABLED', 'THESPORTSDB_KEY', 'SLNEWS_SCOREBOARD_URL', 'SLNEWS_IMAGE_PROXY', 'SLNEWS_WEB_URL')) {
        $fromEnvironment = (Get-Item "env:$name" -ErrorAction SilentlyContinue).Value
        if ($fromEnvironment) { $defines[$name] = $fromEnvironment }
    }
    foreach ($entry in $DartDefine) {
        $parts = $entry -split '=', 2
        if ($parts.Count -eq 2) { $defines[$parts[0]] = $parts[1] }
    }
    # Remove after the -DartDefine merge: otherwise a caller can re-add the
    # Firebase secret and bake it into the APK (and print it) despite the guard.
    $defines.Remove('FIREBASE_GOOGLE_SERVICES_JSON_BASE64')

    $defineArgs = @()
    foreach ($name in ($defines.Keys | Sort-Object)) {
        if ([string]::IsNullOrWhiteSpace($defines[$name])) { continue }
        $defineArgs += "--dart-define=$name=$($defines[$name])"
        $shown = if ($name -match 'KEY|SECRET|TOKEN|FIREBASE') { '<set>' } else { $defines[$name] }
        Write-Host "  define  : $name=$shown"
    }
    if ($defineArgs.Count -eq 0) {
        Write-Warning 'No --dart-define values: sign-in and crash reporting are disabled; public news/video endpoints and bundled fallback content remain available.'
    }
    if ($Aab -and -not $defines.ContainsKey('SENTRY_DSN')) {
        throw 'SENTRY_DSN is required for an AAB; refusing to build an unobservable store artefact.'
    }
    if ($defines.ContainsKey('SLNEWS_API_KEY') -and
        -not [string]::IsNullOrWhiteSpace($defines['SLNEWS_API_KEY'])) {
        Write-Warning 'SLNEWS_API_KEY is set: the static credential is extractable from the binary. Omit it for production; public and Clerk-token authentication are supported.'
    }

    # --- Gates -------------------------------------------------------------------
    & $flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }

    & $PSScriptRoot/check-secrets.ps1
if ($LASTEXITCODE -ne 0) { throw 'secret scan failed' }

if (-not $SkipTests) {
    & $flutter analyze
    if ($LASTEXITCODE -ne 0) { throw 'flutter analyze failed' }
    # 4 workers: measured 5.8 min with coverage vs ~11 min serial. The old
    # serial constraint came from an unreproduced "deadlock" note; default
    # concurrency (one worker per core) was slower than 4 because the extra
    # workers contend on this suite.
    & $flutter test test/core test/data test/features test/sync test/security --concurrency=4
    if ($LASTEXITCODE -ne 0) { throw 'flutter test failed' }
}

    # --- Build -------------------------------------------------------------------
    # Always validate: a stale, placeholder or wrong-project file must not reach
    # Gradle, even when the secret is available and the destination already exists.
    try { & "$PSScriptRoot/restore_google_services.ps1" -RequireReal -LockHeld }
    catch { throw "Firebase config is missing, corrupt, stale or from the wrong project: $($_.Exception.Message)" }

    if ($Aab) {
        # Play Store artefact: an app bundle, not an APK. The bundle is already
        # per-ABI, so -SplitPerAbi is ignored.
        $bundleArgs = @('build', 'appbundle', '--release') + $defineArgs
        & $flutter @bundleArgs
        if ($LASTEXITCODE -ne 0) { throw 'flutter build appbundle failed' }

        $bundle = 'build/app/outputs/bundle/release/app-release.aab'
        if (-not (Test-Path $bundle)) { throw "No AAB produced at $bundle" }
        New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
        $version = (Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*([^\s]+)' |
            Select-Object -First 1).Matches.Groups[1].Value
        $target = Join-Path $OutDir ("SLNews-{0}.aab" -f $version)
        Copy-Item $bundle $target -Force
        $hash = (Get-FileHash $target -Algorithm SHA256).Hash.ToLowerInvariant()
        $sizeMb = [math]::Round((Get-Item $target).Length / 1MB, 1)
        Write-Host ''
        Write-Host "AAB: $target" -ForegroundColor Green
        Write-Host "  version: $version"
        Write-Host "  size   : $sizeMb MB"
        Write-Host "  sha256 : $hash"
        return
    }

    $buildArgs = @('build', 'apk', '--release') + $defineArgs
    if ($SplitPerAbi) { $buildArgs += '--split-per-abi' }
    & $flutter @buildArgs
    if ($LASTEXITCODE -ne 0) { throw 'flutter build apk failed' }

    # --- Collect -----------------------------------------------------------------
    $apkDir = 'build/app/outputs/flutter-apk'
    $apks = Get-ChildItem -Path $apkDir -Filter '*.apk' -File |
        Where-Object { $_.Name -notlike '*unsigned*' }
    if (-not $apks) { throw "No APK produced in $apkDir" }

    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    foreach ($apk in $apks) {
        $target = Join-Path $OutDir $apk.Name
        Copy-Item $apk.FullName $target -Force
        $hash = (Get-FileHash $target -Algorithm SHA256).Hash.ToLowerInvariant()
        $sizeMb = [math]::Round((Get-Item $target).Length / 1MB, 1)
        Write-Host ''
        Write-Host "APK: $target" -ForegroundColor Green
        Write-Host "  size   : $sizeMb MB"
        Write-Host "  sha256 : $hash"
    }
    Write-Host ''
    Write-Host 'Install on a connected device with:' -ForegroundColor Cyan
    Write-Host "  & '$flutter' install --release"
}
finally {
    if ($buildLock) { $buildLock.Dispose() }
    Pop-Location
}
