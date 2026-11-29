# Fails when a tracked file looks like it contains a live credential.
# Deliberately pattern-based: it catches the classes we have actually shipped
# keys for (Firebase service accounts, Google API keys, GitHub/Slack/OpenAI
# tokens, private keys, database URLs) without flagging test placeholders.
$ErrorActionPreference = 'Stop'
$patterns = @(
  @{ Name = 'private key block'; Regex = '-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----' },
  @{ Name = 'Firebase service-account JSON'; Regex = '"private_key"\s*:\s*"-----BEGIN' },
  @{ Name = 'Google API key'; Regex = 'AIza[0-9A-Za-z_\-]{35}' },
  @{ Name = 'GitHub token'; Regex = 'gh[pousr]_[A-Za-z0-9]{36,}' },
  @{ Name = 'Slack token'; Regex = 'xox[baprs]-[A-Za-z0-9-]{10,}' },
  @{ Name = 'OpenAI/Anthropic key'; Regex = 'sk-(ant-)?[A-Za-z0-9_\-]{24,}' },
  @{ Name = 'database URL with password'; Regex = 'postgres(ql)?://[^\s:@/]+:[^\s:@/]+@' }
)

$root = Split-Path $PSScriptRoot -Parent
$files = @(git -C $root ls-files)
if ($LASTEXITCODE -ne 0) {
  throw "git ls-files failed in $root"
}
# The working-tree Firebase config is git-ignored, so git ls-files never lists
# it - but it is exactly what the build packages. Scan it when present.
$localFirebaseConfig = 'android/app/google-services.json'
if ((Test-Path (Join-Path $root $localFirebaseConfig)) -and ($files -notcontains $localFirebaseConfig)) {
  $files += $localFirebaseConfig
}
$findings = New-Object System.Collections.Generic.List[string]
foreach ($file in $files) {
  $file = "$file".Trim()
  if ([string]::IsNullOrWhiteSpace($file)) { continue }
  if ($file -match '(^|/)(build|\.dart_tool|node_modules|\.git)/') { continue }
  # google-services.json is the Firebase client config. If it is ever committed
  # again, still scan it for private keys: the Firebase API key itself is
  # client-side and app-restricted.
  $isFirebaseClientConfig = $file -eq 'android/app/google-services.json'
  # .gitleaks.toml has to name the reviewed public key to allowlist it. Only that
  # exact value is exempt there; any other Google API key is a finding. The value
  # is assembled so this scanner does not match its own source file.
  $isGitleaksConfig = $file -eq '.gitleaks.toml'
  $reviewedFirebaseKey = 'AIzaSyA' + '-ZBEtGoqZrUn2jPKvqaZ3IjvoFdFS8Cs'
  $path = Join-Path (Split-Path $PSScriptRoot -Parent) $file
  if (-not (Test-Path $path -PathType Leaf)) { continue }
  $info = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
  if ($null -eq $info -or $info.Length -gt 2MB) { continue }
  $text = Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue
  if ($null -eq $text) { continue }
  foreach ($pattern in $patterns) {
    # Every match, not just the first: a second key in the same file (for example
    # another Google API key in .gitleaks.toml) must still be reported.
    foreach ($match in [regex]::Matches($text, $pattern.Regex)) {
      $exempt = $false
      if ($pattern.Name -eq 'Google API key') {
        # Only the reviewed public key is exempt, in either file; a different
        # Google key is a finding even inside google-services.json.
        if (($isFirebaseClientConfig -or $isGitleaksConfig) -and $match.Value -eq $reviewedFirebaseKey) { $exempt = $true }
      }
      if ($exempt) { continue }
      $line = ($text.Substring(0, $match.Index) -split "`n").Count
      $entry = "$file`:$line  $($pattern.Name)"
      if (-not $findings.Contains($entry)) { $findings.Add($entry) }
    }
  }
}

if ($findings.Count -gt 0) {
  Write-Host 'Secret scan failed:' -ForegroundColor Red
  $findings | ForEach-Object { Write-Host "  $_" }
  exit 1
}
Write-Host "Secret scan passed ($($files.Count) tracked files)."
