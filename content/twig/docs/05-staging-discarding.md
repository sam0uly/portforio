---
title: staging & discarding
slug: staging-discarding
section: daily workflow
order: 5
sha: 7f2a8c1
accent: lime
lead: Stage or discard a line, a range, a hunk, a file, or a folder without generating a patch.
description: Cursor-scoped staging, visual ranges, instant vs select mode, folder staging, safe discarding, undo stack, and whole-file edge cases in twig.
art: twig-prune-right
---

Staging is not a separate mode. The staging cursor moves through the diff pane as you read, and <kbd>space</kbd> stages or unstages whatever it rests on.

## how the staging cursor picks scope

| cursor position | scope acted on |
| --- | --- |
| file header band | whole file |
| hunk header (`@@ ... @@`) | whole hunk |
| changed line (`+` or `-`) | that line, plus its atomic replacement counterpart |
| <kbd>V</kbd> visual range | every changed line in the selected span |

**Atomic replacement pairs**: when lines are replaced in place, the `-` and `+` halves move together so partial staging never splits a replacement.

**Visual ranges (<kbd>V</kbd>)**: press <kbd>V</kbd> to start a range, extend with <kbd>j</kbd>/<kbd>k</kbd> or page keys (always scoped to one file), then:

- <kbd>space</kbd>: stage, unstage, or mark the selected lines
- <kbd>y</kbd>: copy the selection
- <kbd>x</kbd>: discard the selection
- <kbd>V</kbd> or <kbd>esc</kbd>: cancel the range

Set `"stage": false` in [configuration](./09-configuration.md) if you want <kbd>j</kbd>/<kbd>k</kbd> to scroll without a staging cursor.

## partly staged files

A file with edits in both the index and the working tree appears twice in **Files**: once under **Staged** and once under **Unstaged**. Each row maps to one diff, so <kbd>space</kbd> always has one direction: unstage from Staged, stage from Unstaged.

In all-changes view (<kbd>a</kbd>), both blocks sit in the same scroll and `"side-labels"` in `twig.json` formats their header bands:

| `"side-labels"` value | band appearance in `a` |
| --- | --- |
| `"text"` *(default)* | `── file.go · staged` / `── file.go · unstaged` |
| `"glyph"` | `▲` for index (staged), `◆` for worktree (unstaged) |
| `"off"` | plain filename band with no side suffix |

## instant vs select

`"stage-apply"` in `twig.json` sets when <kbd>space</kbd> writes to the index:

- **`"instant"` (default)**: <kbd>space</kbd> writes immediately, refreshes around your cursor anchor, and pushes onto the undo stack.
- **`"select"`**: <kbd>space</kbd> toggles pending marks on lines, hunks, or <kbd>V</kbd> ranges without writing yet.
  - <kbd>enter</kbd> applies all pending marks in one index write.
  - <kbd>x</kbd> discards all pending marked changes.
  - <kbd>esc</kbd> clears pending marks without touching the repository.

## tree-mode folder staging

In tree view (<kbd>t</kbd>), directory rows accept <kbd>s</kbd> (stage via `git add`) and <kbd>u</kbd> (unstage via `git reset`). Both act on every changed file under that folder at any depth, even inside collapsed subdirectories or excluded by a sidebar filter.

A folder with changes on both sides appears under both **Staged** and **Unstaged**; the footer reports how many files moved.

## discarding safely & undo

<kbd>x</kbd> discards the same scopes as <kbd>space</kbd>: a line (with its counterpart), a <kbd>V</kbd> range, pending `select`-mode marks, a hunk, or a whole file.

### confirmation tiers

`"discard-confirm"` in `twig.json` sets the smallest scope that opens the confirmation modal:

| value | prompts on | discards without prompt |
| --- | --- | --- |
| `"line"` *(default)* | line, hunk, file | none |
| `"hunk"` | hunk, file | single line |
| `"file"` | file | line, hunk |
| `"never"` | none | everything |

### scrollable preview modal

When confirmation is required, twig shows up to 400 lines of the exact changes to discard along with your position in the list:

- <kbd>j</kbd> / <kbd>k</kbd>, <kbd>f</kbd> / <kbd>b</kbd>, <kbd>h</kbd> / <kbd>l</kbd>: scroll vertically and horizontally
- <kbd>enter</kbd>: confirm and discard
- <kbd>esc</kbd> / <kbd>q</kbd> / <kbd>n</kbd>: cancel and keep changes

### stale-file guard

Before writing a partial discard to disk, twig re-reads the file and re-checks the target lines and bytes against what you reviewed. If modified externally in the meantime, it refuses with `"the file changed on disk, press x again"`.

### undo stack

An in-memory undo stack holds up to **32 operations**. <kbd>z</kbd> reverses the last stage, unstage, or discard:

- Undoing a stage or unstage restores the previous index blob OID and mode (or removes the entry if newly added).
- Undoing a discard writes back the exact raw bytes on disk beforehand, preserving original CRLF line endings and file permissions.

## no patches

Synthesising a unified patch for `git apply --cached` breaks on context fuzz, whitespace flags, or missing trailing newlines. Instead, twig blends the selected `Pre` and `Post` line pairs in memory at the byte level into the target blob, writes it with `git hash-object -w --stdin`, and updates the index atomically with `git update-index --cacheinfo <mode>,<oid>,<path>` (or `--force-remove` when unstaging an added file).

Git keeps ownership of `.git/index.lock`, object compression, renames, and file modes (`100644`, `100755`, `120000`, `160000`).

## whole-file-only edge cases

> [!WARN] when partial operations fall back to whole-file
> Where line-by-line blending cannot safely produce an index blob or worktree file, twig restricts staging or discard to the whole file.

| condition | partial stage | partial discard | reason |
| --- | --- | --- | --- |
| binary files | whole-file only | whole-file only | no line structure to merge against |
| submodules (`160000`) | whole-file only | whole-file only | index stores a gitlink commit OID, not blob text |
| symlinks (`120000`) | whole-file only | whole-file only | blob content is the link target path |
| renames & copies | whole-file only | whole-file only | splitting a rename breaks index rename tracking |
| newline-only tail edits | whole-file only | whole-file only | trailing-newline-only changes have no interior line hunk |
| paged diffs (`> 4,096` rows) | whole-file only | whole-file only | paged diffs hold run indexes instead of materialised rows to merge against |
| clean / smudge filters (`gitattributes`) | whole-file only | whole-file only | worktree bytes differ from clean index blobs; whole-file discard delegates to `git restore --worktree` |
| CRLF / line-ending conversion (`core.autocrlf`, `text`) | supported | whole-file only | partial worktree rewrites avoid conflicting with Git's EOL normalisation |

## unmerged & conflict files

Paths left unmerged by a merge, cherry-pick, or rebase have no two clean sides to compare. twig shows the working-tree file verbatim, conflict markers (`<<<<<<<`, `=======`, `>>>>>>>`) and all.
