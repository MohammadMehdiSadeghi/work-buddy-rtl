param(
  [switch]$NoDesktop,
  [switch]$Remove
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Launcher = Join-Path $PSScriptRoot 'launch-windows.ps1'
$Name = 'WorkBuddy RTL'

$desktop = [Environment]::GetFolderPath('Desktop')
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$targets = @((Join-Path $startMenu "$Name.lnk"))
if (-not $NoDesktop) { $targets += (Join-Path $desktop "$Name.lnk") }

if ($Remove) {
  foreach ($target in $targets) { Remove-Item $target -Force -ErrorAction SilentlyContinue }
  Write-Host "Removed: $($targets -join ', ')"
  exit 0
}

$icon = "$env:SystemRoot\System32\shell32.dll,0"
$candidates = New-Object System.Collections.Generic.List[string]
foreach ($name in @('WorkBuddyAI', 'WorkBuddy', 'workbuddy', '@genieworkbuddy-desktop')) {
  $candidates.Add((Join-Path $env:LOCALAPPDATA "Programs\$name")) | Out-Null
  $candidates.Add((Join-Path $env:ProgramFiles $name)) | Out-Null
  $candidates.Add((Join-Path ${env:ProgramFiles(x86)} $name)) | Out-Null
}
$programs = Join-Path $env:LOCALAPPDATA 'Programs'
if (Test-Path $programs) {
  Get-ChildItem $programs -Directory -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -match 'workbuddy|work-buddy'
  } | ForEach-Object { $candidates.Add($_.FullName) | Out-Null }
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
foreach ($candidate in $candidates) {
  $resolved = Resolve-WorkBuddyRoot $candidate
  if ($resolved) { $install = $resolved; break }
}
if ($install) {
  $exe = Get-ChildItem $install -Filter '*.exe' -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match 'workbuddy' } |
    Sort-Object Length -Descending | Select-Object -First 1
  if ($exe) { $icon = $exe.FullName + ',0' }
}

$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
# -Ensure: clicking the shortcut always leaves WorkBuddy running *with* the
# layer. If WorkBuddy is already open without it, that instance is replaced;
# if it is already patched, the launcher raises the window instead.
# -NoProfile keeps the hidden run from loading the user's profile scripts, which
# are a common source of slow starts and of output nobody ever sees.
$arguments = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Launcher`" -Windowless -Ensure"

$shell = New-Object -ComObject WScript.Shell
foreach ($target in $targets) {
  $dir = Split-Path -Parent $target
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $shortcut = $shell.CreateShortcut($target)
  $shortcut.TargetPath = $powershell
  $shortcut.Arguments = $arguments
  $shortcut.WorkingDirectory = $RepoRoot
  $shortcut.IconLocation = $icon
  $shortcut.Description = 'WorkBuddy with Persian font and RTL support'
  $shortcut.Save()
  Write-Host "Created: $target"
}
Write-Host 'Launch WorkBuddy through this shortcut so the patch survives updates.'
