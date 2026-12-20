# wt.ps1 - one git worktree per writer agent (Orca-style isolation), usable by ANY CLI.
#   wt.ps1 new    -Task <slug> [-Cli codex|agy|opencode|claude] [-Repo <dir>] [-Base <ref>]
#   wt.ps1 list   [-Repo <dir>]
#   wt.ps1 diff   -Task <slug> [-Cli <cli>] [-Repo <dir>] [-OutFile <path>]   # diff vs base, for the reviewer
#   wt.ps1 remove -Task <slug> [-Cli <cli>] [-Repo <dir>] [-Force]            # refuses if uncommitted work unless -Force
# Branch: agent/<cli>/<task>   Path: <repo>.wt/<cli>-<task>   (siblings of the repo, never inside it)
# Prints the worktree path on stdout (last line) so callers can pass it as -Dir.
param(
  [Parameter(Position = 0, Mandatory = $true)][ValidateSet('new', 'list', 'diff', 'remove')][string]$Action,
  [string]$Task = '',
  [string]$Cli = 'agent',
  [string]$Repo = (Get-Location).Path,
  [string]$Base = 'HEAD',
  [string]$OutFile = '',
  [switch]$Force
)
$ErrorActionPreference = 'Stop'
function Die($m) { [Console]::Error.WriteLine("[wt] $m"); exit 2 }

$top = (& git -C $Repo rev-parse --show-toplevel 2>$null)
if ($LASTEXITCODE -ne 0 -or -not $top) { Die "not a git repository: $Repo" }
$top = $top.Trim()
if ($Action -ne 'list') {
  if ($Task -notmatch '^[a-z0-9][a-z0-9._-]{0,40}$') { Die "-Task must be a short slug [a-z0-9._-]: '$Task'" }
  if ($Cli  -notmatch '^[a-z0-9][a-z0-9._-]{0,20}$') { Die "-Cli must be a short slug: '$Cli'" }
}
$branch = "agent/$Cli/$Task"
$path   = ($top.TrimEnd('/', '\') + '.wt') + [IO.Path]::DirectorySeparatorChar + "$Cli-$Task"

switch ($Action) {
  'new' {
    if (Test-Path -LiteralPath $path) { Die "already exists: $path (pick another -Task or remove it)" }
    & git -C $top rev-parse --verify --quiet "refs/heads/$branch" *> $null
    if ($LASTEXITCODE -eq 0) { Die "branch exists: $branch (pick another -Task or remove it)" }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
    & git -C $top worktree add -b $branch $path $Base 2>&1 | ForEach-Object { [Console]::Error.WriteLine($_) }
    if ($LASTEXITCODE -ne 0) { Die 'git worktree add failed' }
    $baseSha = (& git -C $top rev-parse --verify $Base 2>$null | Select-Object -First 1)
    if ($baseSha) { & git -C $top config "branch.$branch.agentconnectorbase" $baseSha.Trim() }
    Write-Output $path
  }
  'list' {
    & git -C $top worktree list --porcelain | Select-String -Pattern '^(worktree|branch) ' |
      ForEach-Object { $_.Line }
  }
  'diff' {
    if (-not (Test-Path -LiteralPath $path)) { Die "no such worktree: $path" }
    # merge-base diff incl. uncommitted + untracked-as-intent-to-add, so reviewers see everything the writer did
    & git -C $path add -N . 2>$null
    $curBr = (& git -C $path rev-parse --abbrev-ref HEAD 2>$null | Select-Object -First 1)
    $mb = (& git -C $path config --get "branch.$curBr.agentconnectorbase" 2>$null | Select-Object -First 1)
    if (-not $mb) { $mb = (& git -C $path merge-base HEAD $Base 2>$null); if (-not $mb) { $mb = $Base } }
    $d = & git -C $path diff $mb.Trim() 2>&1 | Out-String
    if ($OutFile) {
      $p = Split-Path -Parent $OutFile; if ($p -and -not (Test-Path $p)) { New-Item -ItemType Directory -Force $p | Out-Null }
      [IO.File]::WriteAllText($OutFile, $d, [System.Text.UTF8Encoding]::new($false))
      Write-Output "saved=$OutFile chars=$($d.Length)"
      & git -C $path diff --stat $mb.Trim()
    } else { Write-Output $d }
  }
  'remove' {
    if (-not (Test-Path -LiteralPath $path)) { Die "no such worktree: $path" }
    $dirty = (& git -C $path status --porcelain)
    if ($dirty -and -not $Force) { Die "worktree has uncommitted changes (review/merge first, or pass -Force):`n$dirty" }
    $a = @('worktree', 'remove', $path); if ($Force) { $a += '--force' }
    & git -C $top @a
    if ($LASTEXITCODE -ne 0) { Die 'git worktree remove failed' }
    # delete branch only if fully merged (-d is safe); otherwise keep it and say so
    & git -C $top branch -d $branch 2>&1 | ForEach-Object { [Console]::Error.WriteLine($_) }
    Write-Output "removed $path"
  }
}
