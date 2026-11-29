---
title: keys, views & mouse
slug: navigation-keys
section: daily workflow
order: 4
sha: c4e91b2
accent: orange
lead: Full-window diffs by default, vim-shaped navigation, mouse copy, and a quiet-screen bonsai.
description: Pane layout, keyboard bindings, escape priority, live search, commit composer, mouse controls, and the pixel bonsai in twig.
art: fast-swallow
---

## pane layout

The window holds up to three panes:

- **Main diff pane** (always visible): active file diff, all-changes stream, or commit diff.
- **Left sidebar** (<kbd>H</kbd>): two tabs, **Files** (staged and unstaged changes) and **Commits** (recent history). Switch tabs with <kbd>1</kbd> and <kbd>2</kbd>.
- **Right sidebar** (<kbd>L</kbd>): changed files of the commit open in **Commits**.

<kbd>tab</kbd> and <kbd>shift+tab</kbd> cycle focus across visible panes; <kbd>?</kbd> toggles the inline help drawer at the bottom.

## global & view toggles

| key | action | persistence |
| --- | --- | --- |
| <kbd>q</kbd> / <kbd>ctrl+c</kbd> | quit twig | none |
| <kbd>?</kbd> | toggle inline help drawer | none |
| <kbd>r</kbd> / <kbd>R</kbd> / <kbd>ctrl+r</kbd> | force refresh repository status and diffs | none |
| <kbd>1</kbd> / <kbd>2</kbd> | switch to **Files** / **Commits** tab | none |
| <kbd>tab</kbd> / <kbd>shift+tab</kbd> | focus next / previous visible pane | none |
| <kbd>H</kbd> / <kbd>L</kbd> | toggle left / right sidebar | saved to `twig.json` |
| <kbd>t</kbd> | toggle tree / flat file listing | session-only |
| <kbd>a</kbd> | toggle all-changes view (every changed file in one scroll) | session-only |
| <kbd>v</kbd> | toggle unified / side-by-side split view | saved to `twig.json` |
| <kbd>w</kbd> | toggle soft line wrap | saved to `twig.json` |
| <kbd>o</kbd> | fold or unfold active metadata, file band, or hunk | none |
| <kbd>m</kbd> | toggle smooth spring-animated scrolling (`smooth-scroll`) | saved to `twig.json` |
| <kbd>Z</kbd> | toggle ignore whitespace | session-only |
| <kbd>c</kbd> | cycle hunk context lines (`0 → 1 → 3 → 5 → 8`) | session-only |
| <kbd>y</kbd> / <kbd>Y</kbd> | copy patch (or active <kbd>V</kbd> selection) / copy current hunk | none |
| <kbd>n</kbd> / <kbd>N</kbd> | next / previous search match or matching note | none |
| <kbd>M</kbd> / <kbd>X</kbd> | add review note on cursor line / drop note(s) at cursor | none |
| <kbd>C</kbd> / <kbd>P</kbd> | open commit composer / push current branch | none |

> [!FYI] persisted toggles & split-view mutual exclusion
> <kbd>H</kbd>, <kbd>L</kbd>, <kbd>v</kbd>, <kbd>w</kbd>, and <kbd>m</kbd> write back to `twig.json`; <kbd>t</kbd>, <kbd>a</kbd>, <kbd>Z</kbd>, and <kbd>c</kbd> stay session-only.
> Split view (<kbd>v</kbd>) and soft wrap (<kbd>w</kbd>) are mutually exclusive: turning one on turns the other off.

## main diff navigation

| key | action |
| --- | --- |
| <kbd>j</kbd> / <kbd>k</kbd>, <kbd>↑</kbd> / <kbd>↓</kbd> | move staging cursor (or scroll when `stage: false`) one row |
| <kbd>f</kbd> / <kbd>b</kbd>, <kbd>pgdn</kbd> / <kbd>pgup</kbd>, <kbd>d</kbd>, <kbd>ctrl+d</kbd> / <kbd>ctrl+u</kbd> | move a screenful or half-page down / up |
| <kbd>g</kbd> / <kbd>home</kbd>, <kbd>G</kbd> / <kbd>end</kbd> | jump to first / last actionable row |
| <kbd>h</kbd> / <kbd>l</kbd>, <kbd>←</kbd> / <kbd>→</kbd> | scroll horizontally (when soft wrap is off) |
| <kbd>[</kbd> / <kbd>]</kbd> | previous / next hunk (moves viewport and cursor) |
| <kbd>J</kbd> / <kbd>K</kbd> | next / previous file |
| <kbd>/</kbd> | open live search in the diff |

Bare <kbd>u</kbd> is kept free of scrolling so it always stays **unstage**; use <kbd>ctrl+u</kbd>, <kbd>b</kbd>, or <kbd>pgup</kbd> to page up.

For staging, visual ranges, discard, and undo (<kbd>space</kbd>, <kbd>V</kbd>, <kbd>x</kbd>, <kbd>z</kbd>), see [staging & discarding](./05-staging-discarding.md).

## sidebar navigation

Shared by the left sidebar (**Files** / **Commits**) and the right sidebar (**Commit Files**):

| key | action |
| --- | --- |
| <kbd>j</kbd> / <kbd>k</kbd>, <kbd>↑</kbd> / <kbd>↓</kbd> | move selection down / up |
| <kbd>enter</kbd> / <kbd>l</kbd> / <kbd>→</kbd> | open diff, jump to file in a commit or all-changes view, or expand/collapse a tree folder |
| <kbd>/</kbd> | filter active sidebar list |
| <kbd>s</kbd> / <kbd>u</kbd> | stage / unstage selected file or entire directory (Files tab) |

## escape priority

<kbd>esc</kbd> clears the highest-priority active state in fixed order:

1. Clear an active diff search query.
2. Clear an active filter in the right commit-files sidebar.
3. Clear an active filter in the left sidebar.
4. Clear an active <kbd>V</kbd> visual range or pending `select`-mode staging marks.
5. Return focus from the right commit-files sidebar to the main diff pane.

On the main diff pane with none of these active, <kbd>esc</kbd> does nothing. Use <kbd>tab</kbd> / <kbd>shift+tab</kbd> to focus the left sidebar, or <kbd>H</kbd> to open it first.

## folding & the yellow read rail

In **Commits**, a yellow rail rides the margin as you scroll, resting on the section at the top of the reading window: commit metadata, a file band, or a hunk header. Pressing <kbd>o</kbd> folds or unfolds whatever the rail marks. In single-file and all-changes diffs, <kbd>o</kbd> folds or unfolds the file or hunk under the cursor.

## search & filtering

Press <kbd>/</kbd> in the focused pane to search or filter as you type:

- **Literal first, regex on demand**: matches case-insensitive literal substrings by default, switching to regex as soon as the query contains a metacharacter (`\.+*?()[]{}^$|`).
- **Two-phase live diff search**: visible rows highlight immediately while the full document scans in the background, including paged diffs over 4,096 rows. Step matches with <kbd>n</kbd> and <kbd>N</kbd>.
- **Review note search**: `/tag:` matches every note in the diff; `/tag:<name>` (e.g. `/tag:todo`, `/tag:warn`) narrows to one tag.
- **Commits filter**: <kbd>/</kbd> in **Commits** filters across subject, body, author, hash, and date.

## commit composer & push

<kbd>C</kbd> opens the inline commit composer: a summary of staged files above a 3-line scrollable message box.

| key | action |
| --- | --- |
| <kbd>ctrl+s</kbd> / <kbd>ctrl+enter</kbd> | create the commit |
| <kbd>ctrl+a</kbd> | toggle `--amend` (replaces `HEAD`) |
| <kbd>esc</kbd> | cancel and return to the diff |

<kbd>P</kbd> pushes the current branch in the background; a spinner and status notice track it in the footer.

## mouse interactions

- **Chrome & tabs**: click **Files**, **Commits**, or `? Help`.
- **Sidebars**: click an entry to select it; scroll either sidebar with the wheel.
- **Cursor placement**: click any row in the main diff pane to place the staging cursor there.
- **Drag to copy**: drag across diff text to select exact characters; release copies to the clipboard. Leading diff signs (`+`, `-`, space) at column 0 are stripped, and split view locks selection to the starting column. For whole-line patch copies, use <kbd>V</kbd>, extend with <kbd>j</kbd>/<kbd>k</kbd>, then <kbd>y</kbd>.
- **Scroll wheel**: glides when `smooth-scroll` is on and pulls the staging cursor back into view if scrolling leaves it behind.

---

## the quiet-screen pixel bonsai

When a working tree is clean, or a repository has no commits yet (empty commits hide both sidebars so the canvas gets the whole window), twig grows an interactive pixel bonsai.

| key | action |
| --- | --- |
| <kbd>h</kbd> / <kbd>l</kbd> | adjust wind (`-3` to `+3`) |
| <kbd>space</kbd> | send a gust through the branches |
| <kbd>b</kbd> | sprout another tree (up to 5) |
| <kbd>c</kbd> | cycle the 3 leaf palettes (`mint`, `lime`, `rose`) |
| <kbd>m</kbd> | trigger a bloom burst |
| <kbd>z</kbd> | prune |
| <kbd>x</kbd> | replant |

Nothing here changes your repository or git state; saving a file brings the diff back.
