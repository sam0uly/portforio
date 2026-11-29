---
title: configuration
slug: configuration
section: pipelines & config
order: 9
sha: 9e4b2c7
accent: purple
lead: Every option in twig.json, where it is loaded from, and which toggles write back to disk.
description: Config file discovery, all 19 twig.json keys, live reload, atomic saves, and layout toggles.
art: bonsai-teacup-shears
---

No configuration file is required. To override defaults (context lines, split view, borderless chrome, staging mode, debounce timing), place a `twig.json` file in your config directory. Every key is optional; omitted keys keep their built-in defaults.

---

## config file discovery

Twig resolves its config path in precedence order, stopping at the first source that applies:

1. **`--config <path>`**: explicit CLI flag. A named path **must exist**; twig returns an error if the file is missing or unreadable.
2. **`$TWIG_CONFIG`**: environment variable pointing to a JSON file, useful for per-repository `direnv` profiles or wrapper scripts. If the file does not exist, twig falls back to built-in defaults.
3. **`$XDG_CONFIG_HOME/twig/twig.json`**: standard XDG path when `XDG_CONFIG_HOME` is set.
4. **`$HOME/.config/twig/twig.json`**: fallback when `XDG_CONFIG_HOME` is unset.

CLI flags (`-U`, `-w`, `--wrap`, `--line-numbers`, `--sidebar-width`, `--no-watch`) override the matching keys in `twig.json` for that invocation.

---

## default `twig.json`

Every supported key with its built-in default:

```json title="twig.json"
{
  "context": 3,
  "ignore-whitespace": false,
  "wrap": false,
  "line-numbers": true,
  "borderless": false,
  "sidebar-width": 32,
  "show-left-sidebar": false,
  "show-right-sidebar": false,
  "smooth-scroll": true,
  "watch": true,
  "follow": true,
  "watch-debounce": 120,
  "log-limit": 200,
  "split-view": false,
  "syntax": true,
  "stage": true,
  "stage-apply": "instant",
  "discard-confirm": "line",
  "side-labels": "text"
}
```

---

## complete reference

All 19 keys in `twig.json`, their bounds, CLI overrides, and interactive keybindings:

| Key | Type | Default | Valid values / bounds | CLI flag | Interactive key |
| --- | --- | --- | --- | --- | --- |
| `context` | `int` | `3` | `>= 0` (clamped at `0`) | `-U`, `--unified` | <kbd>c</kbd> cycles `0, 1, 3, 5, 8` *(session)* |
| `ignore-whitespace` | `bool` | `false` | `true`, `false` | `-w`, `--ignore-whitespace` | <kbd>Z</kbd> *(session)* |
| `wrap` | `bool` | `false` | `true`, `false` | `--wrap` | <kbd>w</kbd> *(persists; disables `split-view`)* |
| `line-numbers` | `bool` | `true` | `true`, `false` | `--line-numbers` | - |
| `borderless` | `bool` | `false` | `true`, `false` | *(config-only)* | - |
| `sidebar-width` | `int` | `32` | `>= 10` cells, capped at `width / 2` | `--sidebar-width` | - |
| `show-left-sidebar` | `bool` | `false` | `true`, `false` | - | <kbd>H</kbd> *(persists)* |
| `show-right-sidebar` | `bool` | `false` | `true`, `false` | - | <kbd>L</kbd> *(persists)* |
| `smooth-scroll` | `bool` | `true` | `true`, `false` | - | <kbd>m</kbd> *(persists)* |
| `watch` | `bool` | `true` | `true`, `false` | `--no-watch` | - |
| `follow` | `bool` | `true` | `true`, `false` | - | - |
| `watch-debounce` | `int` | `120` | milliseconds; `0` uses `120`, non-zero clamped to `[10, 2000]` | - | - |
| `log-limit` | `int` | `200` | `>= 1` commits | - | - |
| `split-view` | `bool` | `false` | `true`, `false` | - | <kbd>v</kbd> *(persists; disables `wrap`)* |
| `syntax` | `bool` | `true` | `true`, `false` | - | - |
| `stage` | `bool` | `true` | `true`, `false` | - | - |
| `stage-apply` | `string` | `"instant"` | `"instant"` \| `"select"` | - | - |
| `discard-confirm` | `string` | `"line"` | `"line"` \| `"hunk"` \| `"file"` \| `"never"` | - | - |
| `side-labels` | `string` | `"text"` | `"text"` \| `"glyph"` \| `"off"` | - | - |

Unrecognised string values for `stage-apply`, `discard-confirm`, or `side-labels` fall back silently to their defaults instead of failing at start-up.

---

## live hot-reload & atomic persistence

Edits to `twig.json` apply without restarting `twig`. While the TUI is running, twig polls the config file's stat signature every **1 s**. An outside edit reloads immediately, updates the panes, and flashes `config reloaded` in the footer.

Five visual toggles persist automatically to `twig.json`:

- <kbd>H</kbd>: `show-left-sidebar`
- <kbd>L</kbd>: `show-right-sidebar`
- <kbd>v</kbd>: `split-view` *(also sets `wrap` to `false`)*
- <kbd>w</kbd>: `wrap` *(also sets `split-view` to `false`)*
- <kbd>m</kbd>: `smooth-scroll`

Every save writes indented JSON to a temp file (`.twig-*.json`) in the target directory, creates parent directories if needed, closes the file, and atomically renames it over `twig.json`. A concurrent process or reload tick never reads a truncated file.

Inspection toggles stay **session-only** so quick checks never rewrite your defaults: <kbd>c</kbd> (`context`), <kbd>Z</kbd> (`ignore-whitespace`), <kbd>t</kbd> (tree vs flat file list), and <kbd>a</kbd> (all-changes document).

> [!FYI] pinned `twig pager` sessions never write `twig.json`
> [`twig pager`](./08-git-pager-pipes.md) loads `twig.json` on start-up so your layout applies, but interactive toggles remain local to that session and are never saved back to disk.

---

## layout & workflow options in detail

### `borderless`

`"borderless": true` removes the box-drawing frame from every pane and separates adjacent panes with one blank column. Focused panes keep the full CharmTone palette; unfocused panes mute their item colours. Config-only, with no CLI flag.

### `side-labels`

In all-changes view (<kbd>a</kbd>), a partly staged file gets two blocks: one for the index and one for the working tree. `side-labels` sets how their file bands mark each side:

- `"text"` *(default)*: appends a readable suffix, e.g. `── semi.txt · staged` and `── semi.txt · unstaged`.
- `"glyph"`: appends one character (`▲` for staged/index, `◆` for unstaged/worktree), handy in narrow terminals.
- `"off"`: leaves the filename alone.

### `stage`

`"stage": true` (default) enables the line, hunk, and file staging cursor in the diff pane. Set `"stage": false` for a read-only diff pane where <kbd>j</kbd> and <kbd>k</kbd> scroll the viewport directly.

### `stage-apply`

Controls when a staging action writes to git's index:

- `"instant"` *(default)*: <kbd>space</kbd> stages or unstages immediately (like `git add -p`); <kbd>z</kbd> reverses it.
- `"select"`: <kbd>space</kbd> marks lines, hunks, or files as pending without touching the index yet. Press <kbd>enter</kbd> to apply all pending marks in one pass, or <kbd>esc</kbd> to clear them.

### `discard-confirm`

Smallest <kbd>x</kbd> discard scope that opens the scrollable confirmation preview before modifying your working tree:

| Value | Prompts before discarding | Applies immediately |
| --- | --- | --- |
| `"line"` *(default)* | Single lines, hunks, and whole files | - |
| `"hunk"` | Hunks and whole files | Single lines |
| `"file"` | Whole files only | Single lines and hunks |
| `"never"` | Nothing | Every scope |

> [!WARN] discards re-verify lines at write time
> Even with `"discard-confirm": "never"`, twig re-checks the target lines right before writing so a file modified concurrently on disk is refused instead of half-applied. Reversible discards stay on the <kbd>z</kbd> undo stack.

See [live watch & follow](./07-live-watch-follow.md) for `watch`, `follow`, and `watch-debounce`, and [syntax highlighting](./10-syntax-highlighting.md) for `syntax`.
