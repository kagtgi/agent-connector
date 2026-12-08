param(
  [switch]$Quick  # Binary + quota check only (0 LLM calls, ~1-2s)
)

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

$delegate = Join-Path $PSScriptRoot 'delegate.ps1'

# Locate real agy.exe
$agyExe = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Google.AntigravityCLI*\agy.exe') -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
if (-not $agyExe) {
  $cmd = Get-Command agy.exe -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Source -notmatch '\.cmd$') { $agyExe = $cmd.Source }
}

if ($agyExe) {
  Write-Output "=== agy quota ==="
  $usage = & $agyExe usage 2>&1 | Out-String
  if ($LASTEXITCODE -eq 0 -and $usage.Trim()) {
    Write-Output $usage.Trim()
  } else {
    Write-Output "(unavailable)"
  }
}

if ($Quick) {
  Write-Output "=== binaries ==="
  Write-Output ("agy      : " + $(if ($agyExe) { "FOUND ($agyExe)" } else { 'MISSING' }))
  $cx = Get-Command codex -ErrorAction SilentlyContinue
  Write-Output ("codex    : " + $(if ($cx) { "FOUND ($($cx.Source))" } else { 'MISSING' }))
  $oc = Get-Command opencode -ErrorAction SilentlyContinue
  Write-Output ("opencode : " + $(if ($oc) { "FOUND ($($oc.Source))" } else { 'MISSING' }))
  exit 0
}

Write-Output "=== live probe (parallel) ==="
$targets = @(
  @{ Name = 'agy (gemini)'; Agent = 'agy';      Model = 'gemini-4-hydrogen-low';             Effort = '' },
  @{ Name = 'agy (claude)'; Agent = 'agy';      Model = 'claude-sonnet-5-5-low';             Effort = '' },
  @{ Name = 'codex';        Agent = 'codex';    Model = $(if ($env:DELEGATE_CODEX_MODEL) { $env:DELEGATE_CODEX_MODEL } else { 'gpt-6-luna' }); Effort = 'low' },
  @{ Name = 'opencode';     Agent = 'opencode'; Model = $(if ($env:DELEGATE_OPENCODE_MODEL) { $env:DELEGATE_OPENCODE_MODEL } else { 'opencode/deepseek-v4.1-flash-free' }); Effort = '' }
)

$results = $targets | ForEach-Object -Parallel {
  $t = $_
  $del = $using:delegate
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $args = @('-NoProfile', '-File', $del, '-Agent', $t.Agent, '-Model', $t.Model, '-Raw', '-Timeout', '60', '-Prompt', 'Reply with exactly: PONG')
  if ($t.Effort) { $args += @('-Effort', $t.Effort) }
  $out = & pwsh @args 2>&1 | Out-String
  $rc = $LASTEXITCODE
  $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  if ($rc -eq 0 -and $out -match '\[agent=') {
    [PSCustomObject]@{ Order = $t.Name; Line = ("{0,-14} : AVAILABLE   ({1}, {2}s)" -f $t.Name, $t.Model, $secs) }
  } else {
    $msg = ($out.Trim() -replace '\s+', ' ')
    if ($msg.Length -gt 180) { $msg = $msg.Substring(0, 180) + '...' }
    [PSCustomObject]@{ Order = $t.Name; Line = ("{0,-14} : UNAVAILABLE ({1}, {2}s) -> {3}" -f $t.Name, $t.Model, $secs, $msg) }
  }
} -ThrottleLimit 4

foreach ($t in $targets) {
  ($results | Where-Object { $_.Order -eq $t.Name } | Select-Object -First 1).Line
}
