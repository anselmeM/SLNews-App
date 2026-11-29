<#
.SYNOPSIS
    Checks for the ways credentials slip into a repository despite .gitignore.

.DESCRIPTION
    Four checks, each catching a different failure mode:

      1. Tracked-but-ignored files. .gitignore does not apply to files already
         in the index, so a file can be "ignored" and still be committed.
      2. Ignore-rule coverage. The rules that must keep keystores, env files,
         the Firebase client config and release artefacts out of git.
      3. Sensitive paths in history, including rename destinations. The reviewed
         entries below are listed for information; anything new fails.
      4. gitleaks over the working tree and the full history. A missing binary is
         a failure: a check that silently skips its main coverage is worse than a
         red build. Pass -SkipGitleaks to opt out explicitly.

.PARAMETER RepoRoot
    Repository to inspect. Defaults to the parent of this script, so CI can run a
    trusted base-branch copy of this script against a pull-request checkout.

.PARAMETER ConfigPath
    gitleaks configuration. Defaults to .gitleaks.toml in RepoRoot; CI points this
    at the trusted base-branch copy.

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
    [string] $RepoRoot,
    [string] $ConfigPath,
    [switch] $SkipGitleaks,
    [string] $GitleaksPath
)

$ErrorActionPreference = 'Stop'

if ($RepoRoot) {
    if (-not (Test-Path $RepoRoot)) { Write-Host "RepoRoot not found: $RepoRoot" -ForegroundColor Red; exit 1 }
    $root = (Resolve-Path $RepoRoot).Path
} else {
    $root = Split-Path -Parent $PSScriptRoot
}
if (-not $ConfigPath) { $ConfigPath = Join-Path $root '.gitleaks.toml' }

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
    # --diff-filter=AR plus --name-status: a rename destination never appears as
    # an "A" entry, so filtering only additions would miss a file renamed into a
    # sensitive path (for example a keystore renamed to .jks).
    Write-Host "`n[3/4] Sensitive paths in history"
    $knownHistory = @(
        # Client-side Firebase config removed in 27f2477; .gitleaks.toml allows
        # only its client API key because that is public by design.
        'android/app/google-services.json',
        # Release artefacts removed in 27f2477.
        'SLNews-1.0.0+43.aab',
        'SLNews-1.0.0-43.apk'
    )
    $pattern = '(^|/)(key\.properties|.*\.jks|.*\.keystore|.*\.p12|.*\.pem|.*\.pfx|\.env.*|google-services\.json|.*\.apk|.*\.aab)$'
    $statusLines = @(& git log --all --pretty=format: --name-status -M --diff-filter=AR)
    $allPaths = New-Object System.Collections.Generic.List[string]
    foreach ($line in $statusLines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $fields = $line -split "`t"
        if ($fields.Count -ge 2 -and $fields[0] -match '^[AR]') {
            # A: status<TAB>path.  R: status<TAB>old<TAB>new (destination last).
            $allPaths.Add($fields[$fields.Count - 1])
        }
    }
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
        if (-not $gitleaks -or -not (Test-Path $gitleaks)) {
            Add-Failure 'gitleaks not found: install it, set GITLEAKS_PATH, or pass -SkipGitleaks to skip credential scanning explicitly (see docs/SECRET-HYGIENE.md)'
        } elseif (-not (Test-Path $ConfigPath)) {
            Add-Failure "gitleaks config not found: $ConfigPath"
        } else {
            & $gitleaks dir . --config $ConfigPath --redact --no-banner --log-level warn
            if ($LASTEXITCODE -ne 0) {
                Add-Failure 'gitleaks found credentials in the working tree'
            } else {
                Add-Ok 'working tree clean (gitleaks)'
            }
            & $gitleaks git . --config $ConfigPath --redact --no-banner --log-level warn --log-opts="--all"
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
