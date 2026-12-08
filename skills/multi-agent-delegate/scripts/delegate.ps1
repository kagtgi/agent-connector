param(
  [Parameter(Mandatory)][string]$Prompt,
  [ValidateSet('auto','agy','codex','opencode','gemini')][string]$Agent = 'auto',
  [ValidateSet('read','write','turbo')][string]$Mode = 'read',
  [switch]$SkipPermissions,
  [switch]$Resume,
  [string]$Dir = (Get-Location).Path,
  [string]$Model = '',
  [string]$Answers = ''
)
# Verified 2026-12-07: codex config default (gpt-6.2-astra) is NOT accessible on this ChatGPT account; gpt-6-luna works.
$CodexModel    = if ($env:DELEGATE_CODEX_MODEL)    { $env:DELEGATE_CODEX_MODEL }    else { 'gpt-6-luna' }
$OpenCodeModel = if ($env:DELEGATE_OPENCODE_MODEL) { $env:DELEGATE_OPENCODE_MODEL } else { 'opencode/deepseek-v4.1-flash-free' }
$quotaRx = '(?i)quota|rate.?limit|429|resource.?exhausted|usage limit|too many requests|not logged in|unauthorized|login required|credit|at capacity|ECONNRESET'
$proto = Get-Content (Join-Path $PSScriptRoot 'protocol.txt') -Raw
$Prompt = $proto + "`n" + $Prompt + $(if ($Answers) { "`n`nClarifications (authoritative answers to your earlier questions):`n" + $Answers } else { '' })
function Say($m) { [Console]::Error.WriteLine('[progress] ' + $m) }
$AgyExe = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Google.AntigravityCLI*\agy.exe') -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
$AgyModel = if ($env:DELEGATE_AGY_MODEL) { $env:DELEGATE_AGY_MODEL } else { 'gemini-4-hydrogen-high' }

function Invoke-Agy {
  $m = if ($Model) { $Model } else { $AgyModel }
  $a = @('--model',$m,'--mode',$(switch ($Mode) { 'write' {'accept-edits'} 'turbo' {'auto'} default {'plan'} }),'--print-timeout','600s')
  if ($SkipPermissions) { $a += '--dangerously-skip-permissions' }  # ONLY when the user explicitly asked
  if ($Resume) { $a += '--continue' }
  $a += @('-p',$Prompt)
  Push-Location $Dir
  try { $out = & $AgyExe @a 2>&1 | Out-String; $code = $LASTEXITCODE } finally { Pop-Location }
  if ($code -eq 0 -and $out.Trim()) { return @{ Code = 0; Out = $out } }
  return @{ Code = [Math]::Max($code,1); Out = $out }
}
function Invoke-Codex {
  $tmp = New-TemporaryFile
  $m = if ($Model) { $Model } else { $CodexModel }
  $a = @('exec','-m',$m,'-s',$(if ($Mode -eq 'read') {'read-only'} else {'workspace-write'}),'-C',$Dir,'--skip-git-repo-check','--ephemeral','-o',$tmp.FullName)
  if ($Mode -eq 'turbo') { $a += '--approve-for-me' }
  $log = $Prompt | & codex @a - 2>&1 | Out-String
  $code = $LASTEXITCODE
  $final = if (Test-Path $tmp) { Get-Content $tmp -Raw } else { '' }
  Remove-Item $tmp -ErrorAction SilentlyContinue
  if ($code -eq 0 -and $final -and $final.Trim()) { return @{ Code = 0; Out = $final } }
  return @{ Code = [Math]::Max($code,1); Out = $log }
}
function Invoke-OpenCode {
  $m = if ($Model) { $Model } else { $OpenCodeModel }
  $a = @('run','--standalone','-m',$m)
  if ($Mode -ne 'read') { $a += '--auto' }
  Push-Location $Dir
  try { $out = $Prompt | & opencode @a 2>&1 | Out-String } finally { Pop-Location }
  if ($out -match 'Error:' -or -not $out.Trim()) { return @{ Code = 1; Out = $out } }
  return @{ Code = 0; Out = $out }
}
function Invoke-Gemini {  # legacy: Google rejects Gemini CLI now (IneligibleTierError); kept in case it gets fixed.
  $a = @('--approval-mode',$(if ($Mode -eq 'write') {'auto_edit'} else {'plan'}),'-o','text')
  if ($Model) { $a += @('-m',$Model) }
  Push-Location $Dir
  try { $out = $Prompt | & gemini @a -p 'Follow the instructions provided on stdin.' 2>&1 | Out-String } finally { Pop-Location }
  return @{ Code = $LASTEXITCODE; Out = $out }
}

$order = switch ($Agent) { 'codex' {@('codex')} 'opencode' {@('opencode')} 'gemini' {@('gemini')} default {@('agy','codex','opencode')} }
foreach ($ag in $order) {
  if ($ag -eq 'agy' -and -not $AgyExe) { [Console]::Error.WriteLine('[agy] not installed'); continue }
  if ($ag -ne 'agy' -and -not (Get-Command $ag -ErrorAction SilentlyContinue)) { [Console]::Error.WriteLine("[$ag] not installed"); continue }
  Say "$ag started (mode=$Mode)"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $r = switch ($ag) { 'agy' { Invoke-Agy } 'codex' { Invoke-Codex } 'opencode' { Invoke-OpenCode } default { Invoke-Gemini } }
  Say ("$ag finished in {0:n0}s (exit $($r.Code))" -f $sw.Elapsed.TotalSeconds)
  if ($r.Out -match '(?s)<<<QUESTION>>>(.*?)<<<END>>>') {
    [Console]::Error.WriteLine("[agent=$ag] QUESTION: the helper needs an answer. Answer it from context, or ask the user; then rerun with -Answers.")
    Write-Output ('<<<QUESTION>>>' + $Matches[1] + '<<<END>>>'); exit 5
  }
  if ($r.Code -eq 0 -and $r.Out -match '(?i)auto-denied|cannot prompt for|requires? (the )?.*permission') {
    [Console]::Error.WriteLine("[agent=$ag] BLOCKED: needs approval. Show the user and ask before escalating (never add -SkipPermissions yourself).")
    Write-Output $r.Out; exit 4
  }
  if ($r.Code -eq 0) { Write-Output "[agent=$ag]"; Write-Output $r.Out; exit 0 }
  $tail = $r.Out.Substring([Math]::Max(0,$r.Out.Length-400))
  if ($r.Out -match $quotaRx) { [Console]::Error.WriteLine("[$ag] quota/auth/network problem, trying next") }
  else { [Console]::Error.WriteLine("[$ag] failed (exit $($r.Code)): $tail") }
}
exit 3
