# Claude Code status line script
# Receives JSON payload on stdin from Claude Code

param()

$ErrorActionPreference = 'SilentlyContinue'

# Force UTF-8 output so emoji render correctly (PS 5.1 defaults to console codepage)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

# Read stdin
$raw = $input | Out-String
if (-not $raw) { $raw = [Console]::In.ReadToEnd() }

# Parse JSON
try {
    $data = $raw | ConvertFrom-Json
} catch {
    exit 0
}

# ANSI helpers (use [char]27 for ESC — Windows PowerShell 5.1 doesn't support `e)
$ESC = [char]27
function ansi($code, $text) { return "$ESC[${code}m${text}$ESC[0m" }

# Color gradient helper: green <40%, yellow 40-70%, orange 70-90%, red >=90%
function pctColor($p) {
    if     ($p -lt 40) { return "38;5;82"  }   # bright green
    elseif ($p -lt 70) { return "38;5;226" }   # yellow
    elseif ($p -lt 90) { return "38;5;208" }   # orange
    else               { return "38;5;196" }   # red
}

# ── 1. Session/weekly usage percentage ──────────────────────────────────────
# Source: rate_limits field that Claude Code injects into the status-line JSON
# payload.  This is the same data shown by the /usage slash command:
#   rate_limits.five_hour.used_percentage  — current 5-hour session quota
#   rate_limits.seven_day.used_percentage  — rolling 7-day weekly quota
# Both are floats 0-100.  We prefer five_hour (matches "Current session: X%"),
# fall back to seven_day, and show "usage:?" in gray when neither is present
# (e.g., the first render before any API response has been received).

$usagePct  = $null
$usageLabel = 'usage'
if ($data.PSObject.Properties['rate_limits']) {
    $rl = $data.rate_limits
    if ($rl.PSObject.Properties['five_hour'] -and $null -ne $rl.five_hour.used_percentage) {
        $usagePct   = [double]$rl.five_hour.used_percentage
        $usageLabel = ''
    } elseif ($rl.PSObject.Properties['seven_day'] -and $null -ne $rl.seven_day.used_percentage) {
        $usagePct   = [double]$rl.seven_day.used_percentage
        $usageLabel = '7d:'
    }
}

if ($null -ne $usagePct) {
    $usageStr = ansi (pctColor $usagePct) ("${usageLabel}{0:F0}%" -f $usagePct)
} else {
    # rate_limits not yet present (no API response yet this session)
    $usageStr = ansi "38;5;240" '?%'
}

# ── 2. Context % out of 500,000 tokens ──────────────────────────────────────
# Strategy (in priority order):
#   A. Read the transcript JSONL at transcript_path and sum input tokens from
#      the most-recent assistant message's usage block:
#        message.usage.input_tokens
#      + message.usage.cache_read_input_tokens
#      + message.usage.cache_creation_input_tokens
#   B. If no usage block is found, estimate from total transcript char count:
#        chars / 4  (standard ~4 chars-per-token heuristic)
#   C. If the transcript is unreadable, fall back to 0 (shows ctx:0.0%).
#
# Note: context_window.total_input_tokens in the payload was always 0 in
# practice, so we ignore it and derive the value from the transcript instead.

$usedTokens  = 0
$transcriptPath = $null
if ($data.PSObject.Properties['transcript_path']) {
    $transcriptPath = $data.transcript_path
}

if ($transcriptPath -and (Test-Path $transcriptPath)) {
    try {
        $lines = [System.IO.File]::ReadAllLines($transcriptPath)
        $totalChars = ($lines | Measure-Object -Property Length -Sum).Sum

        # Walk lines in reverse to find the most-recent assistant usage block
        $foundUsage = $false
        for ($i = $lines.Count - 1; $i -ge 0; $i--) {
            $line = $lines[$i]
            if (-not $line) { continue }
            try {
                $evt = $line | ConvertFrom-Json
                # Assistant messages carry usage under evt.message.usage
                if ($evt.type -eq 'assistant' -and
                    $evt.PSObject.Properties['message'] -and
                    $evt.message.PSObject.Properties['usage']) {

                    $u = $evt.message.usage
                    $inp   = if ($u.PSObject.Properties['input_tokens'])                { [long]$u.input_tokens                } else { 0 }
                    $cRead = if ($u.PSObject.Properties['cache_read_input_tokens'])     { [long]$u.cache_read_input_tokens     } else { 0 }
                    $cWrite= if ($u.PSObject.Properties['cache_creation_input_tokens']) { [long]$u.cache_creation_input_tokens } else { 0 }
                    $usedTokens = $inp + $cRead + $cWrite
                    $foundUsage = $true
                    break
                }
            } catch { continue }
        }

        if (-not $foundUsage) {
            # Fallback: estimate from character count
            $usedTokens = [long]($totalChars / 4)
        }
    } catch {
        $usedTokens = 0
    }
}

$maxTokens = 500000
$ctxPct = if ($maxTokens -gt 0) { [math]::Round(($usedTokens / $maxTokens) * 100, 1) } else { 0 }
$ctxIcon = [char]::ConvertFromUtf32(0x1F9E0)  # 🧠
$ctxStr = ansi (pctColor $ctxPct) ("{0}: {1:F1}%" -f $ctxIcon, $ctxPct)

# ── 3. Model (colored by effort level) ──────────────────────────────────────
# Effort level lives in ~/.claude/settings.json as `effortLevel` (low/medium/
# high). We color the model name itself using WoW rarity colors as a visual
# cue, skipping epic-purple per user preference:
#   low    → uncommon green   (38;5;46)
#   medium → rare blue        (38;5;33)
#   high   → legendary orange (38;5;208)
# Falls back to the original blue (38;5;111) if no effort level is set.
$modelName = ''
if ($data.PSObject.Properties['model'] -and $data.model.PSObject.Properties['display_name']) {
    $modelName = $data.model.display_name
}
$effortLevel = ''
$settingsPath = Join-Path $env:USERPROFILE '.claude\settings.json'
if (Test-Path $settingsPath) {
    try {
        $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
        if ($settings.PSObject.Properties['effortLevel']) {
            $effortLevel = [string]$settings.effortLevel
        }
    } catch {}
}
switch ($effortLevel.ToLower()) {
    'low'    { $modelColor = '38;5;46'  }   # uncommon green
    'medium' { $modelColor = '38;5;33'  }   # rare blue
    'high'   { $modelColor = '38;5;208' }   # legendary orange
    default  { $modelColor = '38;5;111' }   # default blue
}
$modelStr = ansi $modelColor $modelName

# ── 4. Project folder + git branch + Claude Code version ────────────────────
# Rendered as one piece: "project[branch] v1.2.3" — project in blue, branch in
# purple-brackets right up against the name, version muted-grey trailing.
$gitDir = ''
if ($data.PSObject.Properties['workspace'] -and $data.workspace.PSObject.Properties['current_dir']) {
    $gitDir = $data.workspace.current_dir
}
$branch = ''
if ($gitDir -and (Test-Path $gitDir)) {
    $branch = & git -C $gitDir --no-optional-locks rev-parse --abbrev-ref HEAD 2>$null
}
$projName = ''
if ($gitDir) {
    $projName = [System.IO.Path]::GetFileName($gitDir.TrimEnd('/\'))
}
# Project version — discovered by walking a priority chain at the repo root
# (see ~/.claude/CLAUDE.md "Project versioning" for the canonical list).
function Get-ProjectVersion($dir) {
    if (-not $dir -or -not (Test-Path $dir)) { return '' }

    # package.json (Node/JS/userscript)
    $pkg = Join-Path $dir 'package.json'
    if (Test-Path $pkg) {
        try {
            $j = Get-Content $pkg -Raw | ConvertFrom-Json
            if ($j.PSObject.Properties['version'] -and $j.version) { return [string]$j.version }
        } catch {}
    }

    # pyproject.toml [project] version
    $py = Join-Path $dir 'pyproject.toml'
    if (Test-Path $py) {
        try {
            $content = Get-Content $py -Raw
            $m = [regex]::Match($content, '(?ms)^\[project\].*?^\s*version\s*=\s*"([^"]+)"')
            if ($m.Success) { return $m.Groups[1].Value }
        } catch {}
    }

    # Cargo.toml [package] version
    $cargo = Join-Path $dir 'Cargo.toml'
    if (Test-Path $cargo) {
        try {
            $content = Get-Content $cargo -Raw
            $m = [regex]::Match($content, '(?ms)^\[package\].*?^\s*version\s*=\s*"([^"]+)"')
            if ($m.Success) { return $m.Groups[1].Value }
        } catch {}
    }

    # *.csproj <Version>
    try {
        $csproj = Get-ChildItem -Path $dir -Filter '*.csproj' -ErrorAction Stop | Select-Object -First 1
        if ($csproj) {
            $content = Get-Content $csproj.FullName -Raw
            $m = [regex]::Match($content, '<Version>([^<]+)</Version>')
            if ($m.Success) { return $m.Groups[1].Value }
        }
    } catch {}

    # VERSION fallback
    $ver = Join-Path $dir 'VERSION'
    if (Test-Path $ver) {
        try {
            $v = (Get-Content $ver -Raw).Trim()
            if ($v) { return $v }
        } catch {}
    }

    return ''
}

$version = Get-ProjectVersion $gitDir

# Per-project name color override — central registry keyed by project name.
# File: ~/.claude/statusline-colors.json  e.g. { "Sakuya": "38;5;208" }
# The value is a raw ANSI SGR code; falls back to default blue (38;5;75).
# Managed by the /project-color slash command.
$projColor = "38;5;75"
$colorsPath = Join-Path $env:USERPROFILE '.claude\statusline-colors.json'
if ($projName -and (Test-Path $colorsPath)) {
    try {
        $colors = Get-Content $colorsPath -Raw | ConvertFrom-Json
        if ($colors.PSObject.Properties[$projName] -and $colors.$projName) {
            $projColor = [string]$colors.$projName
        }
    } catch {}
}

$projStr = ''
if ($projName) {
    $globeIcon = [char]::ConvertFromUtf32(0x1F30E)  # 🌎
    $projStr = (ansi "38;5;245" "${globeIcon}:") + (ansi $projColor $projName)
    if ($branch) {
        $projStr += ansi "38;5;141" " [$branch]"
    }
    if ($version) {
        $projStr += ansi "38;5;245" " v$version"
    }
}

# ── Assemble ─────────────────────────────────────────────────────────────────
$sep = ansi "38;5;240" " | "

$parts = @($usageStr, $ctxStr, $modelStr)
if ($projStr) { $parts += $projStr }

Write-Host ($parts -join $sep) -NoNewline
