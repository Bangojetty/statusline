---
description: Set the status-line project-name color for the current project only
argument-hint: <color name | 0-255 | reset>
allowed-tools: PowerShell
---

Set the status-line **project-name color** for the *current* project only. The
requested color is: `$ARGUMENTS`

The status line (`~/.claude/statusline.ps1`) reads per-project overrides from a
central registry at `~/.claude/statusline-colors.json`, keyed by project name.
Your job is to update that registry for the current project.

Run the following PowerShell to apply it. Do not ask for confirmation; just run
it and report the result.

```powershell
$arg = "$ARGUMENTS".Trim()
$proj = Split-Path -Leaf (Get-Location).Path
$path = Join-Path $env:USERPROFILE '.claude\statusline-colors.json'

# Friendly name -> xterm-256 SGR code
$names = @{
  red=196; orange=208; amber=214; yellow=226; lime=118; green=82; teal=80
  cyan=51; blue=75; indigo=63; purple=141; magenta=201; pink=213
  white=255; gray=245; grey=245; black=235
}

# Load existing registry (or start fresh)
$reg = @{}
if (Test-Path $path) {
  try {
    (Get-Content $path -Raw | ConvertFrom-Json).PSObject.Properties |
      ForEach-Object { $reg[$_.Name] = $_.Value }
  } catch {}
}

if ($arg -match '^(reset|default|none|clear)$') {
  $reg.Remove($proj) | Out-Null
  $msg = "Removed override for '$proj' (back to default blue)."
}
else {
  # Resolve the SGR code from: full SGR (38;5;N or 38;2;r;g;b), a 0-255 number, or a name
  if ($arg -match '^\d+(;\d+)+$') { $code = $arg }
  elseif ($arg -match '^\d{1,3}$' -and [int]$arg -le 255) { $code = "38;5;$arg" }
  elseif ($names.ContainsKey($arg.ToLower())) { $code = "38;5;$($names[$arg.ToLower()])" }
  else { Write-Host "Unknown color '$arg'. Use a name ($($names.Keys -join ', ')), a 0-255 number, or an SGR code like 38;5;208."; return }

  $reg[$proj] = $code
  $esc = [char]27
  $msg = "Set '$proj' project-name color to $esc[${code}m$proj$esc[0m  (code: $code)."
}

$reg | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
Write-Host $msg
Write-Host "Registry: $path"
```

After running, tell the user the change takes effect on the next status-line
refresh (it repaints automatically within a second or two — no restart needed),
and that they can revert with `/project-color reset`.
