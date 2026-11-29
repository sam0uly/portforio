---
title: cli & commands
slug: cli-usage
section: getting started
order: 3
sha: 0e17a2c
accent: purple
lead: Diff a working tree, the index, a commit, or a range, interactively or piped.
description: Command-line usage, ref and pathspec grammar, persistent and root flags, subcommands, environment variables, and exit codes for twig.
art: twig-notes-left
---

twig uses Git's argument grammar. When stdout is a terminal, it opens the interactive viewer; when stdout is piped or redirected, it prints the diff to stdout.

## everyday invocations

```sh title="terminal"
twig                 # unstaged changes in the working tree
twig --staged        # staged changes in the index
twig HEAD~2          # what a single commit changed
twig main..HEAD      # what a two-ref range changed
twig v1.0 v2.0       # two-ref range, space-separated
twig -C src/app      # run in another repository
twig log             # open directly on the commits tab
twig pager           # read a unified diff from standard input
twig notes           # read, add, or remove local review notes
```

## refs & pathspecs

Positional arguments split at `--`, matching `git`: refs come before `--`, and repo-relative pathspecs (exact file path or directory prefix) come after it.

```sh title="terminal"
twig --staged -- internal/                  # staged changes under internal/
twig main..HEAD -- README.md internal/diff/ # specific paths out of a range
```

| refs before `--` | example | mode | behaviour |
| --- | --- | --- | --- |
| none | `twig` | working tree | live-watched, stageable, shows both staged and unstaged changes |
| none + `--staged` | `twig --staged` | index | live-watched, shows only staged changes; passing a ref with `--staged` errors |
| 1 ref | `twig HEAD~2` | commit | pinned, read-only diff of that commit |
| 1 three-dot ref | `twig main...feature` | merge-base | delegated to `git` to resolve the merge base; pinned, read-only |
| `a..b` or 2 refs | `twig main..HEAD`, `twig v1.0 v2.0` | range | pinned, read-only diff between two refs (both sides required) |
| more than 2 refs | `twig a b c` | error | rejected (`at most two refs`) |

An empty argument after `--` is rejected. With `twig completion` enabled, pressing tab before `--` completes up to two refs from `HEAD`, local branches, tags, and remotes.

## persistent flags

Accepted by `twig` and every subcommand (`log`, `pager`, `notes`):

| flag | short | default | behaviour |
| --- | --- | --- | --- |
| `--chdir <dir>` | `-C` | none | change directory before running; repeatable, applied in order like `git -C` |
| `--config <path>` | none | auto | explicit `twig.json` path; must exist |
| `--color <mode>` | none | `auto` | ANSI colour on text output: `auto`, `always`, or `never` |

## root flags

Accepted by root `twig`. View and diff flags override `twig.json` only when passed on the command line.

| flag | short | default | behaviour |
| --- | --- | --- | --- |
| `--staged` | `-s` | `false` | show staged changes (the index) instead of the working tree |
| `--unified <n>` | `-U` | config (`3`) | context lines around each hunk |
| `--ignore-whitespace` | `-w` | config (`false`) | ignore whitespace changes |
| `--wrap` | none | config (`false`) | soft-wrap long lines (mutually exclusive with split view) |
| `--line-numbers` | none | config (`true`) | display line numbers; pass `--line-numbers=false` to turn off |
| `--sidebar-width <n>` | none | config (`32`) | sidebar pane width in columns |
| `--patch` | none | `false` | print the diff to stdout instead of opening the viewer |
| `--exit-code` | none | `false` | exit `1` silently when differences exist; requires `--patch` or piped stdout |
| `--no-watch` | none | `false` | disable filesystem watching for this session |

> [!FYI] turning off boolean config defaults
> `--line-numbers` defaults to `true` in `twig.json`, so bare `--line-numbers` leaves it on. Pass `--line-numbers=false` to disable it for one run.

## subcommands

### twig log

Opens on the **Commits** tab, with recent commits on the left and the selected commit in the main pane.

```sh title="terminal"
twig log
twig -C ~/src/app log
```

> [!WARN] -n / --limit on twig log
> `-n` / `--limit` is declared on `twig log` and shown in `--help`, but is not yet wired to override `log-limit`. Set `"log-limit"` in `twig.json` instead (default `200`).

### twig pager

Reads a unified diff from stdin. On a terminal it opens the viewer; when piped, it passes bytes through untouched unless `--color always` requests paint. Non-diff input passes straight through. See [git pager & pipes](./08-git-pager-pipes.md).

### twig notes

Reads, adds, removes, and clears local review notes in `.git/twig-notes.json`. Supports code context, `--brief` one-liners, and `--json` for scripts and AI agents. See [review notes](./06-review-notes.md).

### built-in helpers

Wrapped with Charm's `fang`, which adds four helpers:

- `twig --version`: prints the version number and 12-character commit hash.
- `twig --help` (or `twig <subcommand> --help`): formatted command reference.
- `twig completion <bash|zsh|fish|powershell>`: shell completion scripts for refs, flags, and subcommands.
- `twig man`: writes a roff man page to stdout.

## environment variables & exit codes

| variable | behaviour |
| --- | --- |
| `TWIG_CONFIG` | config file path, checked before `XDG_CONFIG_HOME` (overridden by `--config`) |
| `XDG_CONFIG_HOME` | config base directory; reads `$XDG_CONFIG_HOME/twig/twig.json`, falling back to `~/.config/twig/twig.json` |
| `NO_COLOR` | disables ANSI colour under `--color auto`; checked by presence even when empty (`NO_COLOR=`); overridden by `--color always` |

| exit code | meaning |
| --- | --- |
| `0` | succeeded, or `--exit-code` found no differences |
| `1` | error (invalid flag, unknown ref, not a repository, I/O error), or `--exit-code` found differences (silent, no error message) |

Next: [keys, views & mouse](./04-navigation-keys.md) or [configuration](./09-configuration.md).
