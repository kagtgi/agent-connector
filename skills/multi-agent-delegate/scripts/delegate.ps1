param(
  [string]$Prompt = '',
  [string]$PromptFile = '',
  [ValidateSet('auto','agy','codex','opencode','gemini')][string]$Agent = 'auto',
  [ValidateSet('','fast','balanced','deep','code','review','claude-agy','free')][string]$Profile = '',
  [ValidateSet('read','write','turbo')][string]$Mode = 'read',
  [ValidateSet('','low','medium','high','xhigh')][string]$Effort = '',
  [switch]$SkipPermissions,
  [switch]$Resume,
  [string]$ConversationId = '',
  [switch]$Worktree,
  [string]$Isolate = '',
  [string]$OcAgent = '',
  [string]$Dir = (Get-Location).Path,
  [string]$Model = '',
  [string]$Answers = '',
  [string]$OutFile = '',
  [int]$MaxChars = 16000,
  [int]$Timeout = 600,
  [string]$Role = '',
  [string]$Strategy = '',
  [switch]$NoPreflight,
  [switch]$Raw
)

$ErrorActionPreference = 'Continue'
# Git Bash exports PWD (MSYS path of the caller's cwd). Bun/Node-based CLIs (opencode) prefer $PWD over the real cwd, so an
# isolated worktree would silently write into the caller's checkout. Drop it so every child uses its true working directory.
Remove-Item Env:PWD, Env:OLDPWD -ErrorAction SilentlyContinue
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding  = $utf8NoBom
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding           = $utf8NoBom

if ($PromptFile) {
  if (-not (Test-Path -LiteralPath $PromptFile)) {
    [Console]::Error.WriteLine("[delegate] PromptFile not found: $PromptFile"); exit 2
  }
  $filePrompt = Get-Content -LiteralPath $PromptFile -Raw -Encoding utf8
  $Prompt = if ($Prompt) { $Prompt + "`n`n" + $filePrompt } else { $filePrompt }
}
if (-not $Prompt -or -not $Prompt.Trim()) {
  [Console]::Error.WriteLine('[delegate] Missing -Prompt or -PromptFile'); exit 2
}
if (-not (Test-Path -LiteralPath $Dir)) {
  [Console]::Error.WriteLine("[delegate] Dir not found: $Dir"); exit 2
}

if ($Role -and ($Role -notmatch '^[a-z0-9_-]+$' -or -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) "roles\$Role.md")))) { [Console]::Error.WriteLine("[delegate] unknown -Role '$Role' (see roles/)"); exit 2 }
if ($Strategy -and ($Strategy -notmatch '^[a-z0-9_-]+$')) { [Console]::Error.WriteLine("[delegate] bad -Strategy '$Strategy'"); exit 2 }

# -Isolate <task-slug>: give this writer its own git worktree (agent/<cli>/<slug>) for ANY agent; -Dir becomes that worktree.
$IsolatedDir = ''
if ($Isolate) {
  if ($Mode -eq 'read') {
    [Console]::Error.WriteLine('[delegate] -Isolate ignored in read mode (readers share the checkout)')
  } else {
    $cliSlug = if ($Agent -ne 'auto') { $Agent } elseif ($Profile) { $Profile } else { 'agent' }
    $wtOut = & (Get-Process -Id $PID).Path -NoProfile -File (Join-Path $PSScriptRoot 'wt.ps1') new -Task $Isolate -Cli $cliSlug -Repo $Dir
    if ($LASTEXITCODE -ne 0 -or -not $wtOut) { [Console]::Error.WriteLine('[delegate] worktree creation failed'); exit 2 }
    $Dir = (@($wtOut) | Select-Object -Last 1).ToString().Trim()
    $IsolatedDir = $Dir
    [Console]::Error.WriteLine("[progress] isolated worktree: $Dir")
  }
}

$AgyModel      = if ($env:DELEGATE_AGY_MODEL)     { $env:DELEGATE_AGY_MODEL }      else { 'gemini-4-hydrogen-high' }
$CodexModel    = if ($env:DELEGATE_CODEX_MODEL)    { $env:DELEGATE_CODEX_MODEL }    else { 'gpt-6-luna' }
$OpenCodeModel = if ($env:DELEGATE_OPENCODE_MODEL) { $env:DELEGATE_OPENCODE_MODEL } else { 'opencode/deepseek-v4.1-flash-free' }

$quotaRx = '(?i)quota|rate.?limit|429|resource.?exhausted|usage limit|too many requests|not logged in|unauthorized|login required|credit|at capacity|ECONNRESET|model_not_in_accessible_catalog|IneligibleTierError|overloaded|503|529'
# Strict subset: real quota or rate-limit signals (not auth, network, overload). These start a short cooldown for that pool.
$hardQuotaRx = '(?i)quota|usage limit|rate.?limit|\b429\b|resource.?exhausted|too many requests|limit (reached|exceeded)|hit your .{0,20}limit|credits? (exhausted|depleted)'
$blockedRx = '(?i)\bauto-denied\b|cannot prompt for (?:approval|permission)|tool (?:call|use|execution) (?:was )?(?:denied|blocked)|permission denied by (?:policy|sandbox|mode)|blocked by (?:sandbox|approval|permission) policy|requires? (?:user |interactive )?approval to (?:run|execute|edit|write)'

$SkillRoot = Split-Path -Parent $PSScriptRoot
function Get-RoleDef([string]$n) {
  if ($n -notmatch '^[a-z0-9_-]+$') { return $null }
  $f = Join-Path $SkillRoot "roles\$n.md"
  if (-not (Test-Path -LiteralPath $f)) { return $null }
  $t = Get-Content -LiteralPath $f -Raw -Encoding utf8
  $desc = ''; $body = $t
  if ($t -match '(?s)^---\s*\r?\n(.*?)\r?\n---\s*\r?\n(.*)$') {
    $body = $Matches[2].Trim()
    if ($Matches[1] -match '(?m)^description:\s*(.+)$') { $desc = $Matches[1].Trim() }
  }
  return @{ Description = $desc; Prompt = $body }
}
# -Strategy: Orca-2 style "cautious reasoning": the orchestrator picks the solution strategy per task.
if ($Strategy) {
  if ($Strategy -notmatch '^[a-z0-9_-]+$') { [Console]::Error.WriteLine("[delegate] bad -Strategy '$Strategy'"); exit 2 }
  $sf = Join-Path $SkillRoot 'strategies.txt'
  $line = Get-Content -LiteralPath $sf -Encoding utf8 | Where-Object { $_ -like "$Strategy|*" } | Select-Object -First 1
  if (-not $line) { [Console]::Error.WriteLine("[delegate] unknown -Strategy '$Strategy' (see strategies.txt)"); exit 2 }
  $Prompt = "STRATEGY ($Strategy): " + $line.Substring($Strategy.Length + 1) + "`n`n" + $Prompt
}
if ($Role) {
  $rd = Get-RoleDef $Role
  if (-not $rd) { [Console]::Error.WriteLine("[delegate] unknown -Role '$Role' (see roles/)"); exit 2 }
  $Prompt = $rd.Prompt + "`n`n[task]`n" + $Prompt
}
$fullPrompt = if ($Raw) { $Prompt } else {
  $proto = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'protocol.txt') -Raw -Encoding utf8
  $proto.TrimEnd() + "`n" + $Prompt
}
if ($Answers) {
  $fullPrompt += "`n`nClarifications (authoritative answers to your earlier questions):`n" + $Answers
}

function Say($m) { [Console]::Error.WriteLine('[progress] ' + $m) }

function Find-Agy {
  $candidates = @()
  $winget = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Google.AntigravityCLI*\agy.exe') -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending
  if ($winget) { $candidates += $winget.FullName }
  $candidates += @(
    (Join-Path $env:LOCALAPPDATA 'Programs\AntigravityCLI\agy.exe'),
    (Join-Path $HOME '.local\bin\agy.exe')
  )
  $cmd = Get-Command agy.exe -ErrorAction SilentlyContinue
  if ($cmd) { $candidates += $cmd.Source }
  foreach ($c in ($candidates | Select-Object -Unique)) {
    if ($c -and (Test-Path -LiteralPath $c) -and ($c -notmatch '\.cmd$')) {
      if ($c -match 'Google\.AntigravityCLI') { return $c }
      $h = & $c --help 2>&1 | Out-String
      if ($h -match '--print' -and $h -match '--mode') { return $c }
    }
  }
  return $null
}

$AgyExe = Find-Agy

# Quota preflight (agy + codex): scripts/quota.mjs reads live quota (agy usage --json, codex app-server rate limits).
#   exhausted (< 3% left in any enabled window, or runtime cooldown) -> step skipped; low (< 15%) -> warn and go on;
#   unknown (no node, no data) -> go on. -NoPreflight disables. Without node, agy falls back to the rounded text from `agy usage`.
$QuotaJs = Join-Path $PSScriptRoot 'quota.mjs'
$HaveNode = [bool](Get-Command node -ErrorAction SilentlyContinue)
$script:QuotaSkips = @()
function Get-QuotaState([string]$agent, [string]$model) {
  if ($agent -eq 'opencode') { return @{ State = 'ok'; Reason = '' } }
  if ($HaveNode -and (Test-Path -LiteralPath $QuotaJs)) {
    $qa = @($QuotaJs, '--check', "${agent}:$model")
    if ($AgyExe) { $qa += @('--agy', $AgyExe) }
    $out = (& node @qa 2>$null | Out-String).Trim()
    $st = switch ($LASTEXITCODE) { 0 { 'ok' } 10 { 'low' } 11 { 'exhausted' } default { 'unknown' } }
    return @{ State = $st; Reason = ($out -replace '^[a-z]+:\s*', '') }
  }
  if ($agent -eq 'agy' -and $AgyExe -and $model -match '^(gemini|claude|gpt)') {
    $pool = if ($model -match '^gemini') { 'Gemini Models' } else { 'Claude and GPT models' }
    try { $txt = (& $AgyExe usage 2>&1 | Out-String) } catch { return @{ State = 'unknown'; Reason = '' } }
    foreach ($ln in ($txt -split "`r?`n")) { if ($ln -like "$pool*" -and $ln -match '(Weekly|Five Hour) Limit Remaining\s+0%') { return @{ State = 'exhausted'; Reason = "$pool at 0% (install node for exact numbers)" } } }
  }
  return @{ State = 'unknown'; Reason = '' }
}
function Set-QuotaCooldown([string]$agent, [string]$model) {
  if ($HaveNode -and (Test-Path -LiteralPath $QuotaJs)) { & node $QuotaJs --mark "${agent}:$model" 2>$null | Out-Null }
}

function Invoke-Agy([string]$targetModel, [string]$targetEffort) {
  $m = if ($targetModel) { $targetModel } else { $AgyModel }
  $agyMode = switch ($Mode) { 'write' { 'accept-edits' } 'turbo' { 'auto' } default { 'plan' } }
  $a = @('--model', $m, '--mode', $agyMode, '--disable-slash-commands', '--output-format', 'json', '--print-timeout', "${Timeout}s")
  if ($targetEffort) { $a += @('--effort', $targetEffort) }
  if ($SkipPermissions) { $a += '--dangerously-skip-permissions' }  # ONLY when user explicitly asked
  if ($ConversationId) { $a += @('--conversation', $ConversationId) }
  elseif ($Resume) { $a += '--continue' }

  $promptTmp = $null
  $sendPrompt = $fullPrompt
  if ($fullPrompt.Length -gt 8000) {
    $promptDir = Join-Path ([IO.Path]::GetTempPath()) ("delegate-prompt-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $promptDir | Out-Null
    $promptTmp = Join-Path $promptDir 'task.txt'
    [IO.File]::WriteAllText($promptTmp, $fullPrompt, $utf8NoBom)
    $a += @('--add-dir', $promptDir)
    $sendPrompt = "Read the full task instructions in `"$promptTmp`" and execute them exactly."
  }
  $a += @('-p', $sendPrompt)

  $errTmp = New-TemporaryFile
  Push-Location -LiteralPath $Dir
  try {
    $rawOut = & $AgyExe @a 2>$errTmp.FullName | Out-String
    $code = $LASTEXITCODE
  } finally {
    Pop-Location
    if ($promptTmp) { Remove-Item -LiteralPath $promptTmp -ErrorAction SilentlyContinue }
  }
  $rawErr = if (Test-Path -LiteralPath $errTmp.FullName) { Get-Content -LiteralPath $errTmp.FullName -Raw -Encoding utf8 } else { '' }
  Remove-Item -LiteralPath $errTmp.FullName -ErrorAction SilentlyContinue

  $conv = ''
  $text = ''
  $jsonParsed = $false
  if ($rawOut -and $rawOut.Trim().StartsWith('{')) {
    try {
      $j = $rawOut | ConvertFrom-Json -ErrorAction Stop
      $jsonParsed = $true
      if ($j.conversation_id) { $conv = [string]$j.conversation_id }
      if ($null -ne $j.response) { $text = [string]$j.response }
      if ($code -eq 0 -and $text.Trim()) {
        return @{ Code = 0; Out = $text; Model = $m; Conv = $conv }
      }
    } catch { }
  }
  $combined = ($rawOut + "`n" + $rawErr).Trim()
  if ($code -eq 0 -and $rawOut.Trim() -and -not $jsonParsed) {
    return @{ Code = 0; Out = $rawOut; Model = $m; Conv = $conv }
  }
  return @{ Code = [Math]::Max($code, 1); Out = $combined; Model = $m; Conv = $conv }
}

function Invoke-Codex([string]$targetModel, [string]$targetEffort) {
  $tmp = New-TemporaryFile
  $m = if ($targetModel) { $targetModel } else { $CodexModel }
  $sb = if ($Mode -eq 'read') { 'read-only' } else { 'workspace-write' }
  $a = @('exec', '-m', $m, '-s', $sb, '-C', $Dir, '--skip-git-repo-check', '--ephemeral', '-c', 'notify=[]', '-o', $tmp.FullName)
  if ($targetEffort) { $a += @('-c', "model_reasoning_effort=$targetEffort") }
  if ($Worktree) { $a += '--worktree' }
  if ($Mode -eq 'turbo') { $a += '--approve-for-me' }
  if ($SkipPermissions) { $a += '--dangerously-bypass-approvals-and-sandbox' }  # ONLY when user explicitly asked

  $log = $fullPrompt | & codex @a - 2>&1 | Out-String
  $code = $LASTEXITCODE
  $final = if (Test-Path -LiteralPath $tmp.FullName) { Get-Content -LiteralPath $tmp.FullName -Raw -Encoding utf8 } else { '' }
  Remove-Item -LiteralPath $tmp.FullName -ErrorAction SilentlyContinue
  if ($code -eq 0 -and $final -and $final.Trim()) {
    return @{ Code = 0; Out = $final; Model = $m; Conv = '' }
  }
  return @{ Code = [Math]::Max($code, 1); Out = $log; Model = $m; Conv = '' }
}

function Invoke-OpenCode([string]$targetModel, [string]$targetEffort) {
  $m = if ($targetModel) { $targetModel } else { $OpenCodeModel }
  $a = @('run', '--standalone', '--format', 'json', '-m', $m)
  if ($Mode -ne 'read') { $a += '--auto' }
  if ($OcAgent) {
    $a += @('--agent', $OcAgent)
    # Built-in roles are injected inline (OPENCODE_CONFIG_CONTENT) so the user's opencode config is never touched.
    $rd = Get-RoleDef $OcAgent
    if ($rd) {
      $def = @{ description = $rd.Description; mode = 'subagent'; model = $m; prompt = $rd.Prompt }
      if ($Mode -eq 'read') {
        $def.permission = @{ edit = 'deny'; bash = @{ '*' = 'deny'; 'git status*' = 'allow'; 'git diff*' = 'allow'; 'git log*' = 'allow'; 'git show*' = 'allow' } }
      }
      $env:OPENCODE_CONFIG_CONTENT = (@{ agent = @{ $OcAgent = $def } } | ConvertTo-Json -Depth 8 -Compress)
    }
  }
  if ($ConversationId) { $a += @('--session', $ConversationId) }
  elseif ($Resume) { $a += '--continue' }

  $errTmp = New-TemporaryFile
  Push-Location -LiteralPath $Dir
  try {
    $rawOut = $fullPrompt | & opencode @a 2>$errTmp.FullName | Out-String
    $code = $LASTEXITCODE
  } finally {
    Pop-Location
  }
  $rawErr = if (Test-Path -LiteralPath $errTmp.FullName) { Get-Content -LiteralPath $errTmp.FullName -Raw -Encoding utf8 } else { '' }
  Remove-Item -LiteralPath $errTmp.FullName -ErrorAction SilentlyContinue

  $chunks = New-Object System.Collections.Generic.List[string]
  $errors = New-Object System.Collections.Generic.List[string]
  $conv = ''
  foreach ($line in ($rawOut -split "`r?`n")) {
    $t = $line.Trim()
    if (-not $t -or -not $t.StartsWith('{')) { continue }
    try {
      $ev = $t | ConvertFrom-Json -ErrorAction Stop
      if (-not $conv -and $ev.sessionID) { $conv = [string]$ev.sessionID }
      if ($ev.type -eq 'text' -and $ev.part -and $null -ne $ev.part.text) {
        $chunks.Add([string]$ev.part.text)
      } elseif ($ev.type -eq 'error') {
        $errors.Add(($ev | ConvertTo-Json -Compress))
      }
    } catch { }
  }
  $text = ($chunks -join '')
  if ($code -eq 0 -and $errors.Count -eq 0 -and $text.Trim()) {
    return @{ Code = 0; Out = $text; Model = $m; Conv = $conv }
  }
  $errText = if ($errors.Count -gt 0) { $errors -join "`n" } else { ($rawErr + "`n" + $rawOut).Trim() }
  return @{ Code = [Math]::Max($code, 1); Out = $errText; Model = $m; Conv = $conv }
}

function Invoke-Gemini([string]$targetModel) {
  $a = @('--approval-mode', $(if ($Mode -eq 'write') { 'auto_edit' } else { 'plan' }), '-o', 'text')
  if ($targetModel) { $a += @('-m', $targetModel) }
  Push-Location -LiteralPath $Dir
  try { $out = $fullPrompt | & gemini @a -p 'Follow the instructions provided on stdin.' 2>&1 | Out-String; $code = $LASTEXITCODE } finally { Pop-Location }
  return @{ Code = $code; Out = $out; Model = $targetModel; Conv = '' }
}

# Build execution plan: array of @{ Agent; Model; Effort }
$plan = @()
if ($Agent -ne 'auto') {
  $plan = @(@{ Agent = $Agent; Model = $Model; Effort = $Effort })
} elseif ($Profile) {
  $plan = switch ($Profile) {
    'fast' { @(
      @{ Agent = 'agy';      Model = 'gemini-4-hydrogen-high';             Effort = $Effort },
      @{ Agent = 'opencode'; Model = $OpenCodeModel;                       Effort = '' },
      @{ Agent = 'codex';    Model = $CodexModel;                          Effort = $(if ($Effort) { $Effort } else { 'low' }) }
    ) }
    'balanced' { @(
      @{ Agent = 'agy';      Model = 'gemini-4-carbon-high';               Effort = $Effort },
      @{ Agent = 'agy';      Model = 'gemini-4-hydrogen-high';             Effort = $Effort },
      @{ Agent = 'codex';    Model = $CodexModel;                          Effort = $(if ($Effort) { $Effort } else { 'medium' }) },
      @{ Agent = 'opencode'; Model = $OpenCodeModel;                       Effort = '' }
    ) }
    'deep' { @(
      @{ Agent = 'agy';      Model = 'gemini-4-neon-high';                 Effort = $Effort },
      @{ Agent = 'agy';      Model = 'claude-opus-5-5-high';               Effort = $Effort },
      @{ Agent = 'codex';    Model = $CodexModel;                          Effort = $(if ($Effort) { $Effort } else { 'high' }) }
    ) }
    'code' { @(
      @{ Agent = 'codex';    Model = $CodexModel;                          Effort = $(if ($Effort) { $Effort } else { 'high' }) },
      @{ Agent = 'agy';      Model = 'claude-sonnet-5-5-high';             Effort = $Effort },
      @{ Agent = 'agy';      Model = 'gemini-4-neon-high';                 Effort = $Effort },
      @{ Agent = 'opencode'; Model = $OpenCodeModel;                       Effort = '' }
    ) }
    'review' { @(
      @{ Agent = 'agy';      Model = 'gemini-4-neon-high';                 Effort = $Effort },
      @{ Agent = 'codex';    Model = $CodexModel;                          Effort = $(if ($Effort) { $Effort } else { 'high' }) },
      @{ Agent = 'agy';      Model = 'claude-opus-5-5-high';               Effort = $Effort }
    ) }
    'claude-agy' { @(
      @{ Agent = 'agy';      Model = 'claude-sonnet-5-5-high';             Effort = $Effort },
      @{ Agent = 'agy';      Model = 'claude-opus-5-5-high';               Effort = $Effort },
      @{ Agent = 'agy';      Model = 'gemini-4-neon-high';                 Effort = $Effort }
    ) }
    'free' { @(
      @{ Agent = 'opencode'; Model = $OpenCodeModel;                       Effort = '' },
      @{ Agent = 'agy';      Model = 'gemini-4-hydrogen-low';              Effort = '' }
    ) }
  }
  if ($Model -and $plan.Count -gt 0) { $plan[0].Model = $Model }
} else {
  $plan = @(
    @{ Agent = 'agy';      Model = $(if ($Model) { $Model } else { $AgyModel }); Effort = $Effort },
    @{ Agent = 'codex';    Model = $CodexModel;                                  Effort = $Effort },
    @{ Agent = 'opencode'; Model = $OpenCodeModel;                               Effort = '' }
  )
}

foreach ($step in $plan) {
  $ag = $step.Agent
  $sm = $step.Model
  $se = $step.Effort
  if (-not $sm) {
    $sm = switch ($ag) { 'agy' { $AgyModel } 'codex' { $CodexModel } 'opencode' { $OpenCodeModel } default { '' } }
  }
  if ($ag -eq 'agy' -and -not $AgyExe) { [Console]::Error.WriteLine('[agy] not installed'); continue }
  if ($ag -ne 'agy' -and -not (Get-Command $ag -ErrorAction SilentlyContinue)) { [Console]::Error.WriteLine("[$ag] not installed"); continue }
  if ($ag -ne 'opencode' -and -not $NoPreflight) {
    $q = Get-QuotaState $ag $sm
    if ($q.State -eq 'exhausted') { Say "$ag ($sm) skipped, quota exhausted: $($q.Reason) (use -NoPreflight to force)"; $script:QuotaSkips += "$ag ($sm): $($q.Reason)"; continue }
    if ($q.State -eq 'low') { Say "$ag ($sm) quota low: $($q.Reason)" }
  }

  Say "$ag started (model=$sm mode=$Mode)"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $r = switch ($ag) {
    'agy'      { Invoke-Agy -targetModel $sm -targetEffort $se }
    'codex'    { Invoke-Codex -targetModel $sm -targetEffort $se }
    'opencode' { Invoke-OpenCode -targetModel $sm -targetEffort $se }
    default    { Invoke-Gemini -targetModel $sm }
  }
  $secs = [int][Math]::Round($sw.Elapsed.TotalSeconds)
  Say "$ag finished in ${secs}s (exit $($r.Code))"

  if ($r.Code -eq 0 -and $r.Out -match '(?s)<<<QUESTION>>>(.*?)<<<END>>>') {
    $qBody = $Matches[1]
    if ($qBody -match '(?m)^\s*Q:\s*[^<\s]') {
      [Console]::Error.WriteLine("[agent=$ag] QUESTION: answer from context or ask the user, then rerun with -Answers.")
      Write-Output ('<<<QUESTION>>>' + $qBody + '<<<END>>>'); exit 5
    }
  }
  if ($r.Code -eq 0 -and $r.Out -match $blockedRx) {
    [Console]::Error.WriteLine("[agent=$ag] BLOCKED: needs user approval. Show the user and ask before escalating (never add -SkipPermissions yourself).")
    Write-Output $r.Out; exit 4
  }
  if ($r.Code -eq 0) {
    $meta = "[agent=$ag]"
    if ($r.Model) { $meta += " model=$($r.Model)" }
    if ($r.Conv)  { $meta += " conv=$($r.Conv)" }
    $meta += " time=${secs}s"
    if ($IsolatedDir) { $meta += " wt=$IsolatedDir" }

    $body = $r.Out.TrimEnd()
    if ($OutFile) {
      $parent = Split-Path -Parent $OutFile
      if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
      [IO.File]::WriteAllText($OutFile, $body, $utf8NoBom)
      Write-Output "$meta saved=$OutFile chars=$($body.Length)"
      $previewLen = [Math]::Min(1500, $body.Length)
      Write-Output $body.Substring(0, $previewLen)
      if ($body.Length -gt $previewLen) {
        Write-Output "`n... [truncated; full output saved to $OutFile]"
      }
      exit 0
    }
    if ($MaxChars -gt 0 -and $body.Length -gt $MaxChars) {
      $spill = Join-Path ([IO.Path]::GetTempPath()) ("delegate-out-" + [guid]::NewGuid().ToString('N') + ".txt")
      [IO.File]::WriteAllText($spill, $body, $utf8NoBom)
      $headLen = [int]($MaxChars * 0.7)
      $tailLen = $MaxChars - $headLen
      Write-Output "$meta saved=$spill chars=$($body.Length) truncated=true"
      Write-Output $body.Substring(0, $headLen)
      Write-Output "`n... [$(($body.Length - $MaxChars)) chars omitted; full output at $spill] ...`n"
      Write-Output $body.Substring($body.Length - $tailLen)
      exit 0
    }
    Write-Output $meta
    Write-Output $body
    exit 0
  }

  $tail = $r.Out.Substring([Math]::Max(0, $r.Out.Length - 400))
  $failText = if ($fullPrompt) { $r.Out.Replace($fullPrompt, '') } else { $r.Out }
  if ($failText -match $hardQuotaRx) { Set-QuotaCooldown $ag $sm; Say "$ag ($sm) hit a quota or rate limit at run time: pool on cooldown, trying next"; $script:QuotaSkips += "$ag ($sm): runtime quota error" }
  elseif ($r.Out -match $quotaRx) { [Console]::Error.WriteLine("[$ag] ($sm) auth/network/model problem, trying next") }
  else { [Console]::Error.WriteLine("[$ag] ($sm) failed (exit $($r.Code)): $tail") }
}
if ($script:QuotaSkips.Count -gt 0) { [Console]::Error.WriteLine("[delegate] no helper answered; skipped for quota: " + ($script:QuotaSkips -join " | ")) }
exit 3
