# ScriptRunnerBar

> Run any script, anytime, with just a click.

Turn your scripts folder into a macOS menu bar app, CLI (`srb`), URL links, and MCP tools — with zero config files.

```bash
brew install G1J0SHI/tap/scriptrunnerbar && scriptrunnerbar
```

macOS 26+ · Swift 6.2 (Xcode 26 or Command Line Tools) · MIT

## One script, four interfaces

```zsh
#!/bin/zsh
# @name: Deploy
# @description: Ship a branch to an environment
# @arg env: staging|production = staging
# @arg branch: text = main
# @arg dry-run: flag
# @requires git
# @notify "deploy finished"
# @mcp
./deploy.sh "$@"      # → production main --dry-run
```

Save in `~/Scripts` to get:

- **App form**: picker (`env`), text field (`branch`), toggle (`dry-run`), and pre-run validation.
- **CLI**: `srb run deploy production` (with zsh/bash/fish tab completion).
- **URL link**: `scriptrunnerbar://run/deploy.sh?env=staging`.
- **AI tool**: typed schema via `srb mcp` for Claude, Cursor, or VS Code.

Add `# @confirm: Really deploy?` to require confirmation in the app/terminal (`srb run --yes` overrides; schedules, watchers, chains, and MCP skip it).

## Features

- **Execution**: Concurrent output tabs, `⌃C` interrupt (press twice to kill process group), interactive stdin bar (**Hide Typing**, **End Input**), auto-**Repeat** (10s/30s/1m/5m) with line diffs and failure/recovery alerts, **Run in Terminal** (Terminal/iTerm/Ghostty), **Run with Trace** (`zsh -x`), and one-off **Shell** (`⌥⌘T`).
- **Output**: ANSI colors, in-place progress bars, pretty JSON, clickable URLs and `file:line` links, Find, **Pin & Compare**, **Send To** (pipe to another script), and **Copy as Markdown**.
- **History & Memory**: Day-grouped run history with Run Again and filters, last 20 **Past Runs** per script, and recent/preset arguments.
- **Editor**: WCAG AA syntax highlighting, minimap, `# @` autocomplete, **Edit Header** form, **Check Syntax** (plus `shellcheck`), `⌘`-click jump to helper functions, project search & replace (`⇧⌘F`), and **Version History** snapshots on save.
- **Search & Bar**: Fuzzy Quick Run (`⌘P` / `⌃⌥⌘P`) and list filter (`"gst"` → _Git Standup_), Favorites/Recent/subfolder sections, and status icon + right-click run menu.
- **HTTP Requests**: Paste a `curl` command (`⌘V`) to save it; shows status, timing, headers, and formatted body (long bodies saved to disk). Fills `{{token}}` after parsing from typed args, environments, or `{{name|default}}` (environments are plain text; avoid production secrets).
- **Automation & Chains**: Opt-in `@schedule`/`@watch` automation in Settings, plus multi-step **Chains** (stop on error or **Keep going**) via the app, menu bar, or `srb chain`.

## Header directives

Optional comment headers work with `#`, `//`, `--`, and Raycast `@raycast.*` tags. Arguments arrive quoted as `$1, $2…`; piped input uses stdin with `SRB_INPUT=stdin`; dropped files pass as arguments.

| Directive                                  | Effect                                                                                           |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------ |
| `@name:` `@description:`                   | Display name and subtitle                                                                        |
| `@arg name[?]: type [= default] [-- help]` | Typed inputs: `text`, `number`, `a\|b\|c`, `flag` (`--name`), `file`, `folder`, `repo`, `secret` |
| `@confirm: message`                        | Prompts before running; blocks unattended triggers                                               |
| `@cwd: ~/path`                             | Working directory                                                                                |
| `@requires git jq`                         | Verifies tools exist before running                                                              |
| `@terminal`                                | Always launches in your terminal app                                                             |
| `@schedule weekdays 09:00`                 | Supports `daily HH:MM`, `mon,wed 7:30am`, `every 15m`, cron, `login`, `wake`                     |
| `@watch ~/Downloads`                       | Runs after a file or folder settles                                                              |
| `@highlight "FAILED" red`                  | Highlights matching lines (text or `/regex/`)                                                    |
| `@notify "done"`                           | Sends notification when output matches                                                           |
| `@mcp`                                     | Exposes script as an MCP tool                                                                    |

## 100 built-in tools

Includes starter packs (**Everyday**, **iOS & Xcode**, **Git & GitHub**, **Web & APIs**, **Tidy & Troubleshoot**), capability badges (network, settings, apps), and **Copy to Scripts Folder** for customization. Text tools read piped input or the clipboard.

| Category         | Tools                                                                                                                                                                                                                                     |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Git**          | Dashboard, Sync All Repos, Recent/Stale Branches, Standup Report, Changelog, Reflog, Who Knows This Code, Largest Files in History, My PRs, CI Status, Undo Last Commit, Worktrees, Identity Audit, Open in Browser                       |
| **Dev**          | Project Commands, Open Project, TODO Finder, Lines of Code, Compare .env, Outdated Dependencies, Secret Scanner, Dev Doctor, Homebrew Status, PATH/Environment Inspector, Docker Status, Serve Folder, JSON to Types, Gitignore Generator |
| **Xcode**        | Xcode Info, Simulators, Screenshot, Clean Status Bar, Appearance, Open Link, Send Push, App's Simulator Folder, Provisioning Profiles, Crash Reports, Switch Xcode                                                                        |
| **Network**      | Network Info, Speed Test, DNS Lookup, Flush DNS, Listening Ports, Kill Port, Localhost, Port Check, Wait Until Up, HTTP Headers, HTTP Timing, SSL Check                                                                                   |
| **Text**         | Format JSON, JSON Query, Decode JWT, Encode/Decode, CSV→Markdown, Timestamps, Hash, UUID, Case, Sort & Dedupe, Stats, Regex Tester, Password, Colors, Explain Cron, Dates, Units, URL Parser, Number Bases                                |
| **Files**        | File Info, Compare Files, Duplicates, Recently Changed, Folder Tree, Peek Inside Archive, Resize/Convert Images, Bulk Rename                                                                                                              |
| **System**       | Mac Health, What's Using My Mac, Find Process, Launch Agents, App Inventory, Storage, Big Files, Developer Caches, Find node_modules, Keep Awake, Copy SSH Key                                                                            |
| **Productivity** | Clipboard History, Clean Clipboard, Timer, Work Log, World Clock, Copy Text from Screen, Copy Link as Markdown, QR Code                                                                                                                   |

## Integrations & CLI (`srb`)

- **System-wide**: `⌃⌥⌘R` (window), `⌃⌥⌘P` (Quick Run), Spotlight/Shortcuts **"Run Script"** action (requires Xcode at build time), macOS **Services** (files/text), drag-and-drop (files/text onto a script, scripts or curl files onto the window).
- **Links**: `scriptrunnerbar://run|show|edit|new/<script>?arg=value&background=1`.
- **CLI**: Uses the same scripts, settings, and history, forwarding exit codes:

```bash
srb run build -- --release                  # --json, --in-app, --yes, or piped stdin
git log --oneline | srb run sort-lines reverse
srb search git                              # list, show, history
srb logs build --grep fail                  # search saved outputs
srb new "Name" --edit                       # or: fc -ln -1 | srb save "Name"
srb check --strict                          # syntax check all scripts (pre-commit friendly)
srb chain add ship build test lint && srb chain run ship
srb link standup week                       # print scriptrunnerbar:// URL
srb export -o team.srbundle                 # import: srb import team.srbundle --dry-run
srb mcp --only build,test                   # MCP server (--all, --timeout, --config)
srb doctor                                  # open, completions zsh|bash|fish
```

## Security

- **Links**: Reference scripts by name (never paths), quote/validate inputs, and prompt unless allowed (Settings → Links: Ask, Allowed only, Off).
- **Opt-in execution**: Schedules/watchers require enabling in Settings plus per-script approval; MCP requires `@mcp` and rejects `secret` args and `@confirm` scripts.
- **Data hygiene**: `secret` args are never logged/stored; `srb export` blocks hard-coded secrets; `srb import` won't overwrite without `--overwrite`; outputs stay user-readable locally.

## Keyboard shortcuts

|                      |                                          |                |                           |
| -------------------- | ---------------------------------------- | -------------- | ------------------------- |
| `⌘1`–`⌘4`            | Scripts / Built-ins / Requests / History | `⌘P`           | Quick Run                 |
| `⌘F` / `⇧⌘F`         | Filter / search all scripts              | `⌘D`           | Favorite                  |
| `⌘N` / `⌥⌘N` / `⇧⌘N` | New script / request / built-ins         | `⌥⌘E`          | Request environments      |
| `⌥⌘T`                | Shell                                    | `⇧⌘O` / `⇧⌘R`  | Choose / reveal folder    |
| `⌘R` / `⌥⌘R`         | Refresh / run tab again                  | `⌃C` / `⌘.`    | Interrupt / stop all      |
| `⇧⌘C` / `⌥⌘C`        | Copy output / as Markdown                | `⌥⌘P`          | Send output to a script   |
| `⌘S` / `⌘K`          | Save / clear output                      | `⌥⌘F`          | Find in output            |
| `⇧⌘P` / `⇧⌘D`        | Pin / compare                            | `⌘+` `⌘−` `⌘0` | Text size                 |
| `⇧⌘]` / `⇧⌘[`        | Next / previous tab                      | `⇧⌘W` / `⌥⇧⌘W` | Close tab / finished tabs |
| `⌘,`                 | Settings                                 | `Esc`          | Clear filter / hide       |

## Settings & data

- Configure scripts folder, Launch at Login, global shortcuts, minimap/external editor, link permissions, output/notification/auto-close rules, automation/chains, export/import, MCP, environment PATH/code folders/`NAME=value` vars, preferred terminal, and **Help → Set Up ScriptRunnerBar…**.
- `defaults read com.ScriptRunnerBar.app` (preferences, history, requests, environments)
- `~/Library/Application Support/ScriptRunnerBar/` (run logs, version snapshots, `chains.json`)
- `~/Library/Caches/ScriptRunnerBar/` (built-ins cache, response bodies)

## Install from source & uninstall

- `./Scripts/install.sh [--scripts-dir DIR] [--sign IDENTITY] [--dry-run]` (installs `.app` to `~/Applications`, links `srb` into `~/.local/bin`)
- `brew uninstall scriptrunnerbar` or `./Scripts/uninstall.sh [--scripts] [--brew] [--dry-run]` (`--scripts` moves your scripts folder to Trash)

## Troubleshooting

- **Works in Terminal but not in app**: Scripts load `~/.zprofile`, not `~/.zshrc` (`nvm`/`pyenv`/`conda`); add paths in Settings → Environment and check `srb doctor`.
- **`srb` not found**: Ensure `~/.local/bin` is in `PATH` (Homebrew links it automatically).
- **Global shortcut ignored**: Key combination is already bound by another app.
- **After `brew upgrade` or rebuild**: Toggle Launch at Login off/on once; pass `--sign <identity>` if ad-hoc signatures reset notification permissions.
