# Live quota for agy and codex. Usage: pwsh -File quota.ps1 [-Json] [-Check agy:gemini-4-hydrogen-high] [-NoCache]
param([switch]$Json, [string]$Check = '', [switch]$NoCache)
$js = Join-Path $PSScriptRoot 'quota.mjs'
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Write-Output 'node not found: exact quota needs Node.js. Falling back to `agy usage` (rounded) only.'
  $agy = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Google.AntigravityCLI*\agy.exe') -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
  if ($agy) { & $agy usage } else { Write-Output 'agy: not found' }
  Write-Output 'codex: unknown without node (run /status inside codex).'
  exit 12
}
$a = @($js)
if ($Json) { $a += '--json' }
if ($Check) { $a += @('--check', $Check) }
if ($NoCache) { $a += '--no-cache' }
& node @a
exit $LASTEXITCODE
