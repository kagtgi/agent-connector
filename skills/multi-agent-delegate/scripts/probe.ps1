foreach ($c in 'agy','codex','opencode') {
  $r = pwsh -NoProfile -File "$PSScriptRoot\delegate.ps1" -Agent $c -Prompt 'Reply with exactly: PONG' 2>&1 | Out-String
  if ($LASTEXITCODE -eq 0 -and $r -match '\[agent=') { "$c : AVAILABLE" } else { "$c : UNAVAILABLE -> " + $r.Trim().Substring(0,[Math]::Min(300,$r.Trim().Length)) }
}
"csa installed? " + [bool](Get-Command csa -ErrorAction SilentlyContinue)
