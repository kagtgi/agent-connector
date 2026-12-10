# Installs the skill and the 3 Claude subagents (Windows, PowerShell 7).
$dst = Join-Path $env:USERPROFILE '.claude\skills'
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item -Recurse -Force (Join-Path $PSScriptRoot 'skills\multi-agent-delegate') $dst

$agents = Join-Path $env:USERPROFILE '.claude\agents'
New-Item -ItemType Directory -Force $agents | Out-Null
foreach ($f in Get-ChildItem (Join-Path $PSScriptRoot 'agents') -Filter *.md) {
  $target = Join-Path $agents $f.Name
  if (Test-Path -LiteralPath $target) { Write-Host "Kept existing agent: $target" }
  else { Copy-Item -LiteralPath $f.FullName $target; Write-Host "Installed agent: $target" }
}
Write-Host "Installed to $dst\multi-agent-delegate. Open a new Claude Code session, then try: /multi-agent-delegate"
Write-Host "Check helpers: pwsh -File `"$dst\multi-agent-delegate\scripts\probe.ps1`""
