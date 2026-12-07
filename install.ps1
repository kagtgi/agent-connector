# Installs the skill into ~/.claude/skills (Windows, PowerShell 7).
$dst = Join-Path $env:USERPROFILE '.claude\skills'
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item -Recurse -Force (Join-Path $PSScriptRoot 'skills\multi-agent-delegate') $dst
Write-Host "Installed to $dst\multi-agent-delegate. Open a new Claude Code session, then try: /multi-agent-delegate"
Write-Host "Check helpers: pwsh -File `"$dst\multi-agent-delegate\scripts\probe.ps1`""
