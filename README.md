# dotfiles

My Claude Code setup: the custom PowerShell **status line** and the
**`/project-color`** slash command. Windows-only (the status line is a `.ps1`).

## Layout

```
claude/
  statusline.ps1            # the status-line renderer
  statusline-colors.json    # per-project color overrides (data; seeded once)
  commands/
    project-color.md        # the /project-color slash command
install.ps1                 # copies the above into ~/.claude and wires settings.json
```

## Install on a new machine

```powershell
git clone <your-repo-url> $env:USERPROFILE\dotfiles
& $env:USERPROFILE\dotfiles\install.ps1
```

`install.ps1` is idempotent — re-run it any time to pull updates onto a machine.
It rewrites the `statusLine` entry in `~/.claude/settings.json` using *that*
machine's user path, so it works even if the username differs.

## Updating after you change something locally

The repo is the source of truth. After editing the live files in `~/.claude`,
copy them back into the repo and commit:

```powershell
$src = "$env:USERPROFILE\.claude"
$dst = "$env:USERPROFILE\dotfiles\claude"
Copy-Item "$src\statusline.ps1"            "$dst\statusline.ps1" -Force
Copy-Item "$src\commands\project-color.md" "$dst\commands\project-color.md" -Force
git -C $env:USERPROFILE\dotfiles add -A
git -C $env:USERPROFILE\dotfiles commit -m "update status line / project-color"
git -C $env:USERPROFILE\dotfiles push
```

## Notes

- `statusline-colors.json` is **data**, keyed by project folder name. The
  installer seeds it only if absent, so each machine keeps its own colors.
- To add more slash commands, drop them in `claude/commands/` and add a
  `Copy-Item` line to `install.ps1`.
