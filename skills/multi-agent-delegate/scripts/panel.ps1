# panel.ps1 - run several helper agents in PARALLEL on one task and collect a board (Orca-style fan-out + team reasoning).
#
#   Diverge  : pwsh panel.ps1 -TaskFile t.md -Roles "proposer:agy@gemini-4-neon-high,proposer:codex,proposer:opencode"
#   Critique : pwsh panel.ps1 -Critique <rundir> -Roles "skeptic:opencode,methodologist:codex"     (blind: answers are anonymised + shuffled)
#   Race     : pwsh panel.ps1 -TaskFile t.md -Mode write -Isolate feat -Dir <repo> -Roles "quick:codex,quick:opencode,quick:agy"
#              (one git worktree per entry: agent/<cli>/feat-<n>; compare the diffs, merge the winner yourself)
#
# Entry syntax: role[:agent[@model]]   agent = auto|agy|codex|opencode (default auto). Roles live in ../roles/*.md.
# Exit: 0 at least one entry succeeded, 3 none succeeded, 2 bad usage. Output dir is printed; board.md summarises everything.
param(
  [string]$Task = '',
  [string]$TaskFile = '',
  [string]$Roles = 'proposer:opencode,skeptic:opencode',
  [string]$Dir = (Get-Location).Path,
  [ValidateSet('read','write')][string]$Mode = 'read',
  [string]$Isolate = '',
  [string]$Critique = '',
  [string]$Strategy = '',
  [string]$Out = '',
  [int]$MaxParallel = 3,
  [int]$Timeout = 600,
  [switch]$NoPreflight
)
$ErrorActionPreference = 'Continue'
$delegate = Join-Path $PSScriptRoot 'delegate.ps1'
$pwshExe = (Get-Process -Id $PID).Path
if ($MaxParallel -lt 1) { $MaxParallel = 1 }
if ($MaxParallel -gt 5) { $MaxParallel = 5 }   # hard cap (routing.md: <=3 paid, <=5 free in flight)

# ---- task text ----
$taskText = $Task
if ($TaskFile) {
  if (-not (Test-Path -LiteralPath $TaskFile)) { [Console]::Error.WriteLine("[panel] TaskFile not found: $TaskFile"); exit 2 }
  $taskText = (Get-Content -LiteralPath $TaskFile -Raw -Encoding utf8) + $(if ($Task) { "`n`n$Task" } else { '' })
}
$answers = @()
if ($Critique) {
  if (-not (Test-Path -LiteralPath $Critique)) { [Console]::Error.WriteLine("[panel] Critique dir not found: $Critique"); exit 2 }
  $prevTask = Join-Path $Critique 'task.md'
  if (-not $taskText -and (Test-Path -LiteralPath $prevTask)) { $taskText = Get-Content -LiteralPath $prevTask -Raw -Encoding utf8 }
  $answers = @(Get-ChildItem -LiteralPath $Critique -Filter '*.out.md' | Sort-Object Name)
  if ($answers.Count -eq 0) { [Console]::Error.WriteLine('[panel] no *.out.md in the Critique dir'); exit 2 }
}
if (-not $taskText.Trim()) { [Console]::Error.WriteLine('[panel] need -Task or -TaskFile'); exit 2 }

# ---- run dir ----
if (-not $Out) { $Out = Join-Path ([IO.Path]::GetTempPath()) ("agent-connector\runs\" + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-$PID" + $(if ($Critique) { '-critique' } else { '' })) }
New-Item -ItemType Directory -Force -Path $Out | Out-Null
[IO.File]::WriteAllText((Join-Path $Out 'task.md'), $taskText, [Text.UTF8Encoding]::new($false))

# ---- blind critique material: anonymise + shuffle (Orca-2 "prompt erasing" analogue: critics never see who wrote what or how) ----
$critiqueBlock = ''
if ($Critique) {
  $order = @(0..($answers.Count - 1) | Get-Random -Count $answers.Count)
  $map = [ordered]@{}
  $sb = New-Object System.Text.StringBuilder
  $n = 0
  foreach ($i in $order) {
    $n++
    $map["Answer $n"] = $answers[$i].Name
    [void]$sb.AppendLine("=== Answer $n ===")
    [void]$sb.AppendLine((Get-Content -LiteralPath $answers[$i].FullName -Raw -Encoding utf8).Trim())
    [void]$sb.AppendLine()
  }
  $critiqueBlock = $sb.ToString()
  ($map | ConvertTo-Json) | Set-Content -LiteralPath (Join-Path $Out 'anon-map.json') -Encoding utf8
}

# ---- entries ----
$entries = @()
$seen = @{}
foreach ($spec in ($Roles -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
  $role = $spec; $agent = 'auto'; $model = ''
  if ($spec -match '^([^:]+):(.+)$') { $role = $Matches[1]; $rest = $Matches[2]; if ($rest -match '^([^@]+)@(.+)$') { $agent = $Matches[1]; $model = $Matches[2] } else { $agent = $rest } }
  if ($role -notmatch '^[a-z0-9_-]+$' -or -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) "roles\$role.md"))) { [Console]::Error.WriteLine("[panel] unknown role '$role'"); exit 2 }
  if ($agent -notin 'auto','agy','codex','opencode') { [Console]::Error.WriteLine("[panel] bad agent '$agent'"); exit 2 }
  $seen[$role] = 1 + [int]$seen[$role]
  $name = if ($seen[$role] -gt 1) { "$role-$($seen[$role])" } else { $role }
  $entries += [pscustomobject]@{ Name = $name; Role = $role; Agent = $agent; Model = $model; Proc = $null; Start = $null; Wt = ''; Skip = '' }
}
if ($entries.Count -eq 0) { [Console]::Error.WriteLine('[panel] no entries'); exit 2 }

# ---- quota preflight for entries that name agy or codex explicitly (auto entries are checked by the router) ----
$qjs = Join-Path $PSScriptRoot 'quota.mjs'
if ((Get-Command node -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath $qjs) -and -not $NoPreflight) {
  foreach ($e in $entries) {
    if ($e.Agent -notin 'agy','codex') { continue }
    $qm = $e.Model
    if (-not $qm) { $qm = if ($e.Agent -eq 'agy') { if ($env:DELEGATE_AGY_MODEL) { $env:DELEGATE_AGY_MODEL } else { 'gemini-4-hydrogen-high' } } else { if ($env:DELEGATE_CODEX_MODEL) { $env:DELEGATE_CODEX_MODEL } else { 'gpt-6-luna' } } }
    $o = (& node $qjs --check "$($e.Agent):$qm" 2>$null | Out-String).Trim()
    $code = $LASTEXITCODE
    if ($code -eq 11) { $e.Skip = ($o -replace '^[a-z]+:\s*', ''); [Console]::Error.WriteLine("[panel] $($e.Name) ($($e.Agent)) skipped, quota exhausted: $($e.Skip)") }
    elseif ($code -eq 10) { [Console]::Error.WriteLine("[panel] $($e.Name) ($($e.Agent)) quota low: $($o -replace '^[a-z]+:\s*', '')") }
  }
}

function New-Brief($e) {
  $b = New-Object System.Text.StringBuilder
  if ($Critique) {
    [void]$b.AppendLine('The original task was:'); [void]$b.AppendLine($taskText.Trim()); [void]$b.AppendLine()
    [void]$b.AppendLine('Below are anonymous answers from independent solvers. You do not know who wrote them. Judge them on evidence, not on style or order.')
    [void]$b.AppendLine('Use your role. Reference answers as "Answer N". Be concrete; <= 30 lines.'); [void]$b.AppendLine()
    [void]$b.Append($critiqueBlock)
  } else {
    [void]$b.AppendLine($taskText.Trim())
    [void]$b.AppendLine(); [void]$b.AppendLine('Work independently; other agents get the same task. Be concise (<= 30 lines).')
  }
  $f = Join-Path $Out "$($e.Name).brief.md"
  [IO.File]::WriteAllText($f, $b.ToString(), [Text.UTF8Encoding]::new($false))
  return $f
}

function Start-Entry($e) {
  $brief = New-Brief $e
  $q = { param($s) '"' + ([string]$s).Replace('"', '\"') + '"' }   # Start-Process does not quote array elements that contain spaces
  $args = @('-NoProfile','-File',(& $q $delegate),'-Role',$e.Role,'-PromptFile',(& $q $brief),'-OutFile',(& $q (Join-Path $Out "$($e.Name).out.md")),'-Dir',(& $q $Dir),'-Mode',$Mode,'-Timeout',[string]$Timeout)
  if ($NoPreflight) { $args += '-NoPreflight' }
  if ($e.Agent -ne 'auto') { $args += @('-Agent',$e.Agent) }
  if ($e.Model) { $args += @('-Model',(& $q $e.Model)) }
  if ($Strategy) { $args += @('-Strategy',$Strategy) }
  if ($Isolate -and $Mode -ne 'read') { $args += @('-Isolate',"$Isolate-$($e.Name)") }
  $e.Start = Get-Date
  $e.Proc = Start-Process -FilePath $pwshExe -ArgumentList $args -PassThru -NoNewWindow `
    -RedirectStandardOutput (Join-Path $Out "$($e.Name).log") -RedirectStandardError (Join-Path $Out "$($e.Name).err")
  [Console]::Error.WriteLine("[panel] started $($e.Name) ($($e.Agent)$(if ($e.Model) { '@' + $e.Model }))")
}

# ---- isolation guard: the main checkout must not change while isolated writers run ----
$guard = $Isolate -and $Mode -ne 'read'
$preStatus = ''
if ($guard) { $preStatus = (& git -C $Dir status --porcelain 2>$null | Out-String) }

# ---- run with a concurrency cap ----
$pending = New-Object System.Collections.Queue
$entries | Where-Object { -not $_.Skip } | ForEach-Object { $pending.Enqueue($_) }
$running = @()
while ($pending.Count -gt 0 -or $running.Count -gt 0) {
  $running = @($running | Where-Object { -not $_.Proc.HasExited })
  while ($pending.Count -gt 0 -and $running.Count -lt $MaxParallel) { $e = $pending.Dequeue(); Start-Entry $e; $running += $e }
  Start-Sleep -Milliseconds 700
}

# ---- board ----
$rows = @(); $ok = 0
foreach ($e in $entries) {
  if ($e.Skip) { $rows += "| $($e.Name) | $($e.Agent) | $($e.Model) | QUOTA-SKIP | | | | $($e.Skip) |"; continue }
  $e.Proc.WaitForExit()
  $code = $e.Proc.ExitCode
  $log = Join-Path $Out "$($e.Name).log"
  $head = if (Test-Path -LiteralPath $log) { (Get-Content -LiteralPath $log -TotalCount 1 -Encoding utf8) } else { '' }
  $ag = ''; $mo = ''; $tm = ''; $wt = ''; $chars = ''
  if ($head -match '\[agent=(\S+)\]') { $ag = $Matches[1] }
  if ($head -match 'model=(\S+)') { $mo = $Matches[1] }
  if ($head -match 'time=(\d+)s') { $tm = $Matches[1] }
  if ($head -match 'wt=(\S+)') { $wt = $Matches[1] }
  if ($head -match 'chars=(\d+)') { $chars = $Matches[1] }
  $status = switch ($code) { 0 { 'ok' } 3 { 'no-agent' } 4 { 'BLOCKED' } 5 { 'QUESTION' } default { "exit$code" } }
  if ($code -eq 0) { $ok++ }
  $diff = ''
  if ($wt -and (Test-Path -LiteralPath $wt)) {
    & git -C $wt add -N . 2>$null
    $curBr = (& git -C $wt rev-parse --abbrev-ref HEAD 2>$null | Select-Object -First 1)
    $baseRef = (& git -C $wt config --get "branch.$curBr.agentconnectorbase" 2>$null | Select-Object -First 1); if (-not $baseRef) { $baseRef = 'HEAD' }
    $diff = ((& git -C $wt diff --stat $baseRef 2>$null | Select-Object -Last 1) -as [string])
    if (-not $diff) { $diff = 'no tracked changes' }
  }
  $rows += "| $($e.Name) | $ag | $mo | $status | $tm | $chars | $wt | $diff |"
}
$board = @("# Panel board", "", "run: ``$Out``  mode: $Mode  entries: $($entries.Count)  ok: $ok", "",
  "| entry | agent | model | status | s | chars | worktree | diff |", "|---|---|---|---|---|---|---|---|") + $rows
if ($guard) {
  $postStatus = (& git -C $Dir status --porcelain 2>$null | Out-String)
  if ($postStatus -ne $preStatus) { $board += @("", "**WARNING: the main checkout changed during isolated runs (a helper wrote outside its worktree). Inspect ``git -C `"$Dir`" status`` before merging anything.**") }
}
$board += @("", "Outputs: ``<entry>.out.md``; logs: ``<entry>.log`` / ``.err``.")
if ($Critique) { $board += "Anonymisation key (for you only, never show critics): ``anon-map.json``" }
$board | Set-Content -LiteralPath (Join-Path $Out 'board.md') -Encoding utf8
$board | ForEach-Object { Write-Output $_ }
if ($ok -gt 0) { exit 0 } else { exit 3 }
