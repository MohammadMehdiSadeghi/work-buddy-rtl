param(
  [switch]$Status,
  [switch]$Check,
  [switch]$Restart,
  [switch]$Ensure,
  [switch]$Windowless
)

$ErrorActionPreference = 'Continue'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Launcher = Join-Path $RepoRoot 'tools\launch.mjs'
$LogFile = Join-Path $env:TEMP 'workbuddy-rtl.log'

# The shortcut runs this hidden, so a failure has to leave a trace somewhere a
# person can find: same file the launcher writes to, same path --status prints.
function Fail([string]$message) {
  try { Add-Content -Path $LogFile -Value ("{0}  ERROR {1}" -f (Get-Date -Format o), $message) } catch {}
  Write-Host $message -ForegroundColor Yellow
  exit 1
}

function Test-Node22([string]$exe) {
  if (-not $exe -or -not (Test-Path $exe)) { return $false }
  try {
    $ver = (& $exe -p "process.versions.node.split('.')[0]" 2>$null) | Select-Object -First 1
    return ([int]$ver -ge 22)
  } catch {
    return $false
  }
}

$node = (Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not (Test-Node22 $node)) {
  $node = $null
  $known = @(
    "$env:ProgramFiles\nodejs\node.exe",
    "${env:ProgramFiles(x86)}\nodejs\node.exe",
    "$env:LOCALAPPDATA\Programs\nodejs\node.exe",
    "$env:APPDATA\npm\node.exe"
  )
  # WorkBuddy ships its own Node runtime and does not add it to the persistent
  # PATH, so on a machine without a separate Node install the shortcut used to
  # die here — invisibly, because it runs windowless. Look for the bundled copy.
  $bundledRoot = Join-Path $env:USERPROFILE '.workbuddy-ai\binaries\node\versions'
  if (Test-Path $bundledRoot) {
    $known += Get-ChildItem $bundledRoot -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending |
      ForEach-Object { Join-Path $_.FullName 'node.exe' }
  }
  $node = $known | Where-Object { Test-Node22 $_ } | Select-Object -First 1
}
if (-not $node) {
  Fail 'Node.js 22+ is required: "node" was not found in PATH, and WorkBuddy ships no bundled runtime.'
}

function Get-Candidates {
  $list = New-Object System.Collections.Generic.List[string]
  $local = $env:LOCALAPPDATA
  foreach ($name in @('WorkBuddyAI', 'WorkBuddy', 'workbuddy', '@genieworkbuddy-desktop')) {
    $list.Add((Join-Path $local "Programs\$name")) | Out-Null
    $list.Add((Join-Path $env:ProgramFiles $name)) | Out-Null
    $list.Add((Join-Path ${env:ProgramFiles(x86)} $name)) | Out-Null
  }
  $programs = Join-Path $local 'Programs'
  if (Test-Path $programs) {
    Get-ChildItem $programs -Directory -ErrorAction SilentlyContinue | Where-Object {
      $_.Name -match 'workbuddy|work-buddy'
    } | ForEach-Object { $list.Add($_.FullName) | Out-Null }
  }
  return $list
}

function Resolve-WorkBuddyRoot([string]$dir) {
  if (-not $dir) { return $null }
  if (Test-Path (Join-Path $dir 'resources\app.asar')) { return $dir }
  $versionsDir = Join-Path $dir 'versions'
  if (Test-Path $versionsDir) {
    $subs = Get-ChildItem $versionsDir -Directory -ErrorAction SilentlyContinue | Sort-Object {
      try { [version]$_.Name } catch { [version]'0.0.0.0' }
    } -Descending
    foreach ($sub in $subs) {
      if (Test-Path (Join-Path $sub.FullName 'resources\app.asar')) { return $sub.FullName }
    }
  }
  return $null
}

$install = $null
foreach ($candidate in Get-Candidates) {
  $resolved = Resolve-WorkBuddyRoot $candidate
  if ($resolved) { $install = $resolved; break }
}

if (-not $install) {
  Fail 'WorkBuddy not found — pass -Root to tools/launch.mjs if it lives elsewhere.'
}

# The launcher does the process handling itself (it knows the exact executable
# name and reports a clear message when another instance is open), so -Restart
# is simply forwarded instead of killing by folder path here.
$nodeArgs = @($Launcher, '--root', $install)
if ($Status) { $nodeArgs += '--status' }
if ($Check) { $nodeArgs += '--check' }
if ($Restart) { $nodeArgs += '--restart' }
if ($Ensure) { $nodeArgs += '--ensure' }
if ($Windowless) { $nodeArgs += '--quiet' }

& $node @nodeArgs
exit $LASTEXITCODE
