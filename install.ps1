# install.ps1 — apply these dotfiles onto the current Windows machine.
# Copies the status-line script + /project-color command into ~/.claude and
# wires up the statusLine entry in settings.json. Safe to re-run (idempotent).

$ErrorActionPreference = 'Stop'

$repo    = Split-Path -Parent $MyInvocation.MyCommand.Path
$srcRoot = Join-Path $repo 'claude'
$dest    = Join-Path $env:USERPROFILE '.claude'

New-Item -ItemType Directory -Force -Path (Join-Path $dest 'commands') | Out-Null

# 1. Status-line script (overwrite — repo is source of truth)
Copy-Item (Join-Path $srcRoot 'statusline.ps1') (Join-Path $dest 'statusline.ps1') -Force
Write-Host "  copied statusline.ps1"

# 2. /project-color slash command (overwrite)
Copy-Item (Join-Path $srcRoot 'commands\project-color.md') (Join-Path $dest 'commands\project-color.md') -Force
Write-Host "  copied commands\project-color.md"

# 3. Per-project color registry (DATA — seed only if missing, never clobber)
$colorsDest = Join-Path $dest 'statusline-colors.json'
if (-not (Test-Path $colorsDest)) {
    Copy-Item (Join-Path $srcRoot 'statusline-colors.json') $colorsDest -Force
    Write-Host "  seeded statusline-colors.json"
} else {
    Write-Host "  kept existing statusline-colors.json (not overwritten)"
}

# 4. Wire up settings.json -> statusLine, with this machine's real path.
#    Merge into existing settings so nothing else is lost.
$settingsPath = Join-Path $dest 'settings.json'
if (Test-Path $settingsPath) {
    $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
} else {
    $settings = [pscustomobject]@{}
}

$scriptPath = Join-Path $dest 'statusline.ps1'
$statusLine = [pscustomobject]@{
    type    = 'command'
    command = "powershell -NoProfile -NonInteractive -File `"$scriptPath`""
}

if ($settings.PSObject.Properties['statusLine']) {
    $settings.statusLine = $statusLine
} else {
    $settings | Add-Member -NotePropertyName statusLine -NotePropertyValue $statusLine
}

$settings | ConvertTo-Json -Depth 10 | Set-Content -Path $settingsPath -Encoding UTF8
Write-Host "  wired statusLine in settings.json -> $scriptPath"

Write-Host ""
Write-Host "Done. The status line repaints on the next refresh; /project-color is ready to use."
