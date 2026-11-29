---
title: git pager & pipes
slug: git-pager-pipes
section: pipelines & config
order: 8
sha: 3a6f9d2
accent: orange
lead: Pipe twig into scripts, wire it behind git diff and git show, and pass non-diffs straight through.
description: Non-TTY patch output, exit codes, colour rules, and exact twig pager dispatch behaviour.
art: twig-fork-right
---

When standard output is a terminal, `twig` opens the full-screen TUI. When stdout is piped or redirected, it prints a unified patch instead. Pairing that with `twig pager` covers shell pipelines, CI gates, and git's own diff commands without touching non-diff output.

---

## automatic non-tty output

No separate subcommand is needed to export a diff. Non-TTY stdout skips the TUI and writes a unified diff directly; `--patch` forces text output on an interactive terminal.

`--color` controls ANSI colour on text output:

| Mode | Behaviour |
| --- | --- |
| `--color auto` *(default)* | Colours output on a TTY, stays plain when piped or redirected, and disables colour whenever `NO_COLOR` is set. |
| `--color always` | Emits ANSI colour even when piped or when `NO_COLOR` is set. |
| `--color never` | Always emits plain uncoloured text. |

### shell & ci recipes

```sh title="terminal"
# save a diff to disk (redirection switches out of TUI mode automatically)
twig --patch > change.diff

# gate a script or CI job: exits silently with 1 if the diff is non-empty
twig --patch --exit-code && echo ok

# keep ANSI colour when piping into less
twig --color always --patch | less -R

# honour NO_COLOR in auto mode (plain output even on a TTY)
NO_COLOR=1 twig --patch
```

`--exit-code` mirrors `git diff --exit-code`: exits `0` when clean and `1` silently (no error banner) when differences exist. Because an interactive viewer has no boolean exit status, `--exit-code` requires `--patch` or non-TTY stdout; running `twig --exit-code` directly on a TTY fails with `--exit-code needs --patch or a pipe`.

---

## patch compatibility

Text patches from `twig --patch` come from twig's own diff engine rather than `git diff`. Hunks honour your `context` setting (`-U` or [`twig.json`](./09-configuration.md)) and apply hunk-boundary sliding toward blank lines and dedents (see [architecture & speed](./11-architecture.md)), so the printed patch reads like the TUI pane.

Trailing context required by patch readers is always preserved, so `git apply` accepts `twig --patch` output cleanly.

> [!FYI] when a tool needs git's exact bytes
> Hunk-boundary sliding can shift hunk starts relative to `git diff` for the same edit. Run `git diff` directly when a downstream tool, snapshot test, or checksum expects git's exact byte-for-byte hunk layout.

---

## setting twig as your git pager

Point `pager.diff` and `pager.show` at `twig pager` so `git diff` and `git show` open inside twig:

```sh title="terminal"
git config --global pager.diff "twig pager"
git config --global pager.show "twig pager"
```

> [!WARN] why `pager.diff` and `pager.show`, not `core.pager`
> `twig pager` passes anything that is not a patch straight back out unpaged. Setting `core.pager = twig pager` globally leaves `git log`, `git status`, `git branch`, and `git help` streaming past without `less`. Scoping it to `pager.diff` and `pager.show` keeps `less` for everything else.

Twig is deliberately **not** a `diff.external` driver. `diff.external` replaces git's own diff generator, breaking scripts and hooks that expect standard git diff output. As a pager, twig sits downstream of git: git still computes the diff, and non-interactive consumers receive git's untouched bytes.

---

## exact dispatch rules for `twig pager`

`twig pager` reads stdin, parses it as a patch (retrying after stripping ANSI escapes if git emitted colour), and dispatches strictly in this order:

| # | Condition | Result |
| ---: | --- | --- |
| 1 | Standard input is a TTY | Fails with `pager reads a diff on standard input`. |
| 2 | Non-patch input (`0` parsed files, even after stripping ANSI) | Writes the raw stdin bytes straight to stdout untouched. |
| 3 | Valid patch **and** stdout is a TTY | Opens the read-only pinned TUI. Layout toggles (<kbd>H</kbd>, <kbd>L</kbd>, <kbd>v</kbd>, <kbd>w</kbd>, <kbd>m</kbd>) apply for that session only and **never overwrite `twig.json`**. |
| 4 | Combined merge diff **and** stdout is not a TTY | Writes the raw stdin bytes back unpainted, since multi-parent columns have no plain 2-way unified patch form. |
| 5 | Valid patch, stdout is not a TTY, **and** `--color always` | Writes a freshly coloured unified patch to stdout. |
| 6 | Valid patch, stdout is not a TTY, **and** default (`auto`) or `--color never` | Writes the raw stdin bytes straight through untouched. |

Rules 2, 4, and 6 keep pipes lossless: `git show HEAD | grep ...` and `git diff | patch` get the exact bytes git wrote.

---

## mail patches, colour & merge diffs

`twig pager` handles three common git formats beyond plain two-way unified diffs:

- **Mail patches (`git format-patch`)**: commit metadata and email preambles above the first `diff --git` header are kept and shown above the file list.
- **Pre-coloured git diffs**: if git has `color.diff = always` (or you pipe `git diff --color=always | twig pager`), the parser strips incoming ANSI escapes, re-parses the clean diff, and renders it in CharmTone with [syntax highlighting](./10-syntax-highlighting.md).
- **Combined merge diffs**: multi-parent combined diffs (`diff --cc`) open interactively in the TUI on a terminal and pass back raw and unpainted when piped. In live worktree mode, unmerged conflict paths show the working-tree file directly, conflict markers included: there are no two clean sides to compare, and resolving a conflict starts with reading it.
