---
title: review notes
slug: review-notes
section: daily workflow
order: 6
sha: 5d9c0e4
accent: teal
lead: Local, git-ignored annotations anchored to files, hunks, or lines, readable in the TUI and from the shell.
description: Inline TUI notes, tags and aliases, CLI reference, anchor formats, live reload, drift detection, and JSON schema for twig review notes.
art: twig-notes-left
---

Inside the diff pane, each note renders like an inline footer notice: a coloured tag pill (`FYI`, `TODO`, `WARN`, or `ERROR`) with its icon, followed by the body in that tag's brighter colour on a tinted wash.

## placement in the diff

- **File notes** (and orphaned line notes whose anchored text is absent from the visible diff): above the first hunk.
- **Line notes**: directly beneath the anchored line (or the last line of the range).
- **Hunk notes**: right after the hunk's last changed line.

Long note bodies wrap to the pane width regardless of the diff's `wrap` setting. The cursor lands on note rows like code rows.

## writing & navigating notes in the tui

Press <kbd>M</kbd> on any line to open an inline composer beneath the cursor row; the input grows as you type (up to 2,048 characters).

- Type the body directly, or start with a tag word (`todo: fix this`, `warn`, `error:`) to switch the tag pill live.
- <kbd>tab</kbd>: cycle the tag (`fyi → todo → warn → error`).
- <kbd>alt+enter</kbd>: insert a newline inside a multi-line body.
- <kbd>enter</kbd>: save; <kbd>esc</kbd>: cancel and leave the pane untouched.

Press <kbd>X</kbd> to remove notes:

- On a note row: drops that note.
- On a code line: drops all notes covering that line.

Search notes with <kbd>/</kbd>: `tag:` matches all notes, and `tag:<name>` (e.g. `/tag:todo`) narrows to one tag. <kbd>n</kbd> and <kbd>N</kbd> jump between matches with the cursor landing on each note.

> [!FYI] single-line notes in the tui vs multi-line, hunk & file notes
> <kbd>M</kbd> in the TUI always creates a single-line note on the cursor row. Create file notes, hunk notes, and multi-line ranges via `twig notes add`. All three render inline, except in paged diffs over 4,096 rows where rows are not materialised.

## tags & aliases

Tag matching is case-insensitive and accepts an optional trailing colon at the start of a message body:

| tag | accepted aliases | pill |
| --- | --- | --- |
| `fyi` *(default)* | `info`, `note` | `FYI` |
| `todo` | `fixme` | `TODO` |
| `warn` | `warning`, `hmm` | `WARN` |
| `error` | `err`, `oops` | `ERROR` |

With `twig notes add`, an explicit `--tag` overrides leading-word detection and keeps the body verbatim: `twig notes add app.go:10 --tag fyi -m "warn: logged at startup"` keeps tag `fyi` and body `"warn: logged at startup"`.

## cli reference

```sh title="terminal"
twig notes                                                      # notes grouped by anchor, with surrounding diff context
twig notes --brief                                              # one line per note, no code context
twig notes --json                                               # one JSON object for scripts and AI agents
twig notes --path internal/ui                                   # only notes at or below a path

twig notes add internal/ui/tui.go:120 -m "this hides the cursor" --tag warn
twig notes add internal/ui/tui.go:120-128 -m "todo: simplify this branch"
twig notes add internal/ui/tui.go#3 -m "the whole hunk"
twig notes add internal/ui/tui.go -m "read the header first"
echo "warn: check nil receiver" | twig notes add internal/ui/tui.go:42

twig notes rm n1 n2                                             # remove one or more notes by id
twig notes clear --path internal/ui                             # clear notes under a path (omit --path to clear all)
```

- Without `-m` / `--message`, `twig notes add` reads the body from stdin (trimmed of surrounding whitespace).
- Anchors normalise relative to the repository root, even when run from a subdirectory or through symlinks.
- `twig notes add` prints the new note ID (`n1`, `n2`, ...) to stdout.

## anchor formats

| syntax | kind | resolution |
| --- | --- | --- |
| `path` | `file` | whole file; verifies the path exists in the working tree |
| `path#HUNK` | `hunk` | 1-based hunk index in that file's diff (unstaged first, then staged); snapshots the `@@ ... @@` header |
| `path:LINE` | `lines` | single 1-based line in the working tree; snapshots its text |
| `path:START-END` | `lines` | inclusive 1-based line range in the working tree; snapshots every line in the range |

If a filename contains a colon followed by non-digits, twig treats the colon as part of the path and resolves a file anchor.

## storage & live reload

Notes live in `.git/twig-notes.json` (resolved through Git's git-dir), so they stay local and never appear in `git status`.

Writes go to a temporary file in `.git/` and rename atomically into place. An open `twig` viewer polls `.git/twig-notes.json` every second, so notes written by a script, linter, or AI coding agent appear inline while the pane is open.

## drift detection

Every read (in the TUI, `twig notes`, and `twig notes --json`) checks whether each anchor still holds:

- **Line notes (`lines`)**: store the anchored line text verbatim. When edits shift line numbers, twig searches the file for that text block and follows it: **shifted line numbers do not drift**. Marked `(drifted)` only when the file disappears or the anchored text is edited away.
- **Hunk notes (`hunk`)**: marked `(drifted)` when the file has no diff, the hunk number no longer exists, or its `@@ ... @@` header moved.
- **File notes (`file`)**: marked `(drifted)` when the file no longer exists in the working tree.

Drifted notes are listed with `(drifted)`, not hidden.

---

## json schema for tools & agents

```json title="twig notes --json"
{
  "notes": [
    {
      "created": "2026-11-29T12:15:00Z",
      "kind": "lines",
      "tag": "warn",
      "anchor": "internal/ui/tui.go:120",
      "path": "internal/ui/tui.go",
      "id": "n1",
      "body": "this hides the cursor",
      "text": [
        "\tm.view.ClearCursor()"
      ],
      "context": [
        "  \tm.d = &diff.Diff{Additions: m.allAdds, Deletions: m.allDels}",
        "→ +\tm.view.ClearCursor()",
        "  \tm.view.RestoreCursor(anchor)"
      ],
      "start": 120,
      "end": 120,
      "drifted": false
    }
  ],
  "v": 1
}
```

| field | type | description |
| --- | --- | --- |
| `v` | integer | schema version (`1`) |
| `notes` | array | notes sorted by path, hunk, start line, and ID |
| `id` | string | unique identifier (`n1`, `n2`, ...) |
| `kind` | string | `"file"`, `"hunk"`, or `"lines"` |
| `tag` | string | `"fyi"`, `"todo"`, `"warn"`, or `"error"` |
| `anchor` | string | canonical CLI anchor (`path`, `path#HUNK`, `path:LINE`, or `path:START-END`) |
| `path` | string | repository-relative slash path |
| `body` | string | note body text |
| `created` | string | RFC 3339 UTC timestamp |
| `start`, `end` | integer | 1-based inclusive line bounds (`lines` notes only; omitted otherwise) |
| `hunk`, `header` | integer, string | 1-based hunk number and `@@ ... @@` header (`hunk` notes only; omitted otherwise) |
| `text` | string[] | verbatim lines captured when the note was created (`lines` notes only) |
| `context` | string[] | surrounding diff lines with `→ ` marking anchored rows, or hunk header for `hunk` notes |
| `drifted` | boolean | `true` when the anchor no longer holds |

> [!FYI] --json vs .git/twig-notes.json on disk
> On disk, `.git/twig-notes.json` stores integer enums for `kind` (`0` = file, `1` = hunk, `2` = lines) and `tag` (`0` = fyi, `1` = todo, `2` = warn, `3` = error) plus `next_id`. `twig notes --json` converts them to lowercase strings and adds `anchor`, live `context`, and `drifted`; tools should read `twig notes --json` rather than parsing the file directly.
