<#
.SYNOPSIS
    Checks for the ways credentials slip into a repository despite .gitignore.

.DESCRIPTION
    Four checks, each catching a different failure mode:

      1. Tracked-but-ignored files. .gitignore does not apply to files already
         in the index, so a file can be "ignored" and still be committed.
      2. Ignore-rule coverage. The rules that must keep keystores, env files,
         the Firebase client config and release artefacts out of git.
      3. Sensitive paths in history. The reviewed entries below are listed for
         information; anything new fails, so the list changes deliberately.
      4. gitleaks over the working tree and the full history, when the binary is
         available. CI installs it; locally put it on PATH or set GITLEAKS_PATH.

.PARAMETER SkipGitleaks
    Run only the git-based checks (no binary required).

.PARAMETER GitleaksPath
    Path to gitleaks.exe when it is not on PATH.

.EXAMPLE
    powershell -NoProfile -File scripts/check-exposure.ps1

.NOTES
    Runs on Windows PowerShell 5.1 and PowerShell 7.
#>
[CmdletBinding()]
param(
    [switch] $SkipGitleaks,
    [string] $GitleaksPath
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root

$failures = New-Object System.Collections.Generic.List[string]

function Add-Failure([string] $message) {
    $script:failures.Add($message)
    Write-Host "  FAIL  $message" -ForegroundColor Red
}

function Add-Ok([string] $message) {
    Write-Host "  ok    $message" -ForegroundColor Green
}

try {
    Write-Host "Exposure check: $root" -ForegroundColor Cyan

    # --- 1. tracked but ignored ---------------------------------------------
    Write-Host "`n[1/4] Tracked files that match .gitignore"
    $trackedIgnored = @(& git ls-files -ci --exclude-standard)
    if ($trackedIgnored.Count -eq 0) {
        Add-Ok 'no tracked file matches .gitignore'
    } else {
        foreach ($file in $trackedIgnored) {
            Add-Failure "tracked but ignored: $file (untrack with: git rm --cached `"$file`")"
        }
    }

    # --- 2. ignore-rule coverage -------------------------------------------
    Write-Host "`n[2/4] Ignore-rule coverage"
    $mustIgnore = @(
        'android/key.properties',
        'android/slnews-release.jks',
        'android/release.keystore',
        'android/app/google-services.json',
        '.env',
        '.env.local',
        '.env.production',
        'SLNews-1.0.0.apk',
        'SLNews-1.0.0.aab',
        'secrets.properties'
    )
    foreach ($path in $mustIgnore) {
        & git check-ignore -q --no-index -- $path
        if ($LASTEXITCODE -eq 0) {
            Add-Ok "ignored: $path"
        } else {
            Add-Failure "not ignored: $path"
        }
    }

    # --- 3. sensitive paths in history --------------------------------------
    Write-Host "`n[3/4] Sensitive paths in history"
    $knownHistory = @(
        # Client-side Firebase config removed in 27f2477; .gitleaks.toml allows
        # it because the API key is public by design.
        'android/app/google-services.json',
        # Release artefacts removed in 27f2477.
        'SLNews-1.0.0+43.aab',
        'SLNews-1.0.0-43.apk'
    )
    $pattern = '(^|/)(key\.properties|.*\.jks|.*\.keystore|.*\.p12|.*\.pem|.*\.pfx|\.env.*|google-services\.json|.*\.apk|.*\.aab)$'
    $allPaths = @(& git log --all --pretty=format: --name-only --diff-filter=A) | Where-Object { $_ }
    $sensitive = @($allPaths | Sort-Object -Unique | Where-Object { $_ -match $pattern -and $_ -notmatch '\.example$' })
    $newPaths = @($sensitive | Where-Object { $knownHistory -notcontains $_ })
    if ($newPaths.Count -eq 0) {
        Add-Ok "no new sensitive paths (known: $($sensitive.Count))"
        foreach ($path in $sensitive) { Write-Host "        known: $path" }
    } else {
        foreach ($path in $newPaths) {
            Add-Failure "sensitive path added to history: $path (review before adding it to `$knownHistory)"
        }
    }

    # --- 4. credential patterns --------------------------------------------
    Write-Host "`n[4/4] Credential patterns"
    if ($SkipGitleaks) {
        Write-Host '  skip  gitleaks (-SkipGitleaks)'
    } else {
        $gitleaks = $null
        if ($GitleaksPath) {
            $gitleaks = $GitleaksPath
        } elseif ($env:GITLEAKS_PATH) {
            $gitleaks = $env:GITLEAKS_PATH
        } else {
            $command = Get-Command gitleaks -ErrorAction SilentlyContinue
            if ($command) { $gitleaks = $command.Source }
        }
        if (-not $gitleaks) {
            Write-Host '  warn  gitleaks not found; install it or set GITLEAKS_PATH (see docs/SECRET-HYGIENE.md)' -ForegroundColor Yellow
        } else {
            & $gitleaks dir . --config .gitleaks.toml --redact --no-banner --log-level warn
            if ($LASTEXITCODE -ne 0) {
                Add-Failure 'gitleaks found credentials in the working tree'
            } else {
                Add-Ok 'working tree clean (gitleaks)'
            }
            & $gitleaks git . --config .gitleaks.toml --redact --no-banner --log-level warn --log-opts="--all"
            if ($LASTEXITCODE -ne 0) {
                Add-Failure 'gitleaks found credentials in git history'
            } else {
                Add-Ok 'history clean (gitleaks)'
            }
        }
    }
}
finally {
    Pop-Location
}

if ($failures.Count -gt 0) {
    Write-Host "`n$($failures.Count) exposure check(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host "`nExposure checks passed." -ForegroundColor Green
exit 0
