# ScriptRunnerBar

> Run any script, anytime, with just a click.

A native macOS menu bar app to organize and run scripts and HTTP requests with arguments and live streaming output.

## Features

- **My Scripts**: Run scripts in any language (Bash, Zsh, Python, Node.js, Ruby, Swift, or AppleScript) from your folder.
- **Built-in Scripts**: Curated toolbox of developer utilities and macOS system automation tasks.
- **cURL Requests**: Save, configure, and run HTTP requests with dynamic environment variables.

## Install

Requires macOS 26 or later. Building from source needs Swift 6.2 (Xcode 26 or its Command Line Tools).

```bash
brew install G1J0SHI/tap/scriptrunnerbar
scriptrunnerbar
```

To uninstall: `brew uninstall scriptrunnerbar`

## Shortcuts

| Shortcut           | Action                                 |
| ------------------ | -------------------------------------- |
| `⌃⌥⌘R`             | Show the window from any app           |
| `⌘1` / `⌘2` / `⌘3` | Show My Scripts / Built-ins / Requests |
| `⌘F`               | Filter scripts                         |
| `⌥⌘F`              | Find in output                         |
| `⌘N`               | New script                             |
| `⌥⌘N`              | New request from cURL                  |
| `⇧⌘N`              | Built-in scripts (Toolbox)             |
| `⌥⌘E`              | Edit request environments              |
| `⇧⌘O`              | Choose scripts folder                  |
| `⇧⌘R`              | Show scripts folder in Finder          |
| `⌘D`               | Add to or remove from Favorites        |
| `⌘R`               | Refresh folder                         |
| `⌥⌘R`              | Run the selected tab again             |
| `⌘.`               | Stop all running scripts               |
| `⇧⌘C` / `⌘S`       | Copy / save output                     |
| `⌘K`               | Clear output                           |
| `⇧⌘]` / `⇧⌘[`      | Next / previous tab                    |
| `⇧⌘W` / `⌥⇧⌘W`     | Close tab / close all finished tabs    |
| `⌘,`               | Settings                               |
| `Esc`              | Clear filter / hide window             |
