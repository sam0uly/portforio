---
title: live watch & follow
slug: live-watch-follow
section: daily workflow
order: 7
sha: 8c3b1f0
accent: blue
lead: Save in your editor and watch the diff settle in about a tenth of a second.
description: How twig watches the filesystem, debounces bursts, falls back to polling, and follows edits.
art: twig-sprout-left
---

Keep `twig` open beside an editor or coding agent. Saves appear in roughly 150 ms, unchanged refreshes never repaint the screen, and an idle window uses 0% CPU.

Live watching runs on working-tree and `--staged` views. Pinned views (commits, ranges, and diffs piped into [`twig pager`](./08-git-pager-pipes.md)) have no worktree behind them and never attach a watcher. Turn watching off for one run with `--no-watch`, or permanently in [`twig.json`](./09-configuration.md).

---

## targeted, non-recursive watching

Walking a whole repository tree wastes kernel memory, file descriptors, and start-up time on `node_modules` and build directories. Twig watches non-recursively, tracking only the paths that can change what is on screen:

- **Repository root and `.git`**.
- **`.git/refs` and `.git/logs`**, walked up to **depth 3**, so nested refs such as `refs/heads/topic/x` trigger refreshes even when neither `HEAD` nor `index` changes.
- **Linked worktrees**: the shared `commondir` plus its `refs` and `logs` directories, also walked to depth 3.
- **Working-tree parent directories**: the parent directory of every currently changed path, the selected file, and its immediate neighbours (`prefetchRadius = 2`).
- **Individual files** (only on platforms where directory watches cannot observe content writes, notably macOS `kqueue`): changed, selected, and neighbour working-tree files, plus git state files in `.git` and `commondir`: `index`, `HEAD`, `packed-refs`, `ORIG_HEAD`, `MERGE_HEAD`, `CHERRY_PICK_HEAD`, `REVERT_HEAD`, and `BISECT_LOG`.

As selection moves or new files turn dirty, `Watcher.Sync` reconciles the live watch set in place, adding new targets and releasing stale handles. Handles dropped by the kernel after a delete, rename, or unmount are forgotten immediately and re-added on the next sync.

---

## platform backends

Twig implements native OS backends directly on `golang.org/x/sys` with no watcher library, capped inside each platform's default descriptor and kernel pool budgets:

| Platform | Backend | Dir limit | File limit | Notes |
| --- | --- | ---: | ---: | --- |
| Linux | `inotify` | 512 | 0 | Directory watches report child content writes (`IN_MODIFY`, `IN_CLOSE_WRITE`, creates, deletes, renames); `IN_EXCL_UNLINK` drops unlinked temp-file noise. |
| macOS (`darwin`) | `kqueue` (`O_EVTONLY`) | 96 | 96 | `O_EVTONLY` vnode descriptors need no read permission and never block unmounts; capped well below the common 256 soft fd limit. Needs explicit file watches because directory vnodes only report entry changes. |
| Windows | IOCP `ReadDirectoryChangesW` | 512 | 0 | Non-recursive direct-child watches (`LAST_WRITE`, `SIZE`, file/dir name changes) with a **32 KiB** non-paged kernel buffer per directory, drained by one goroutine on one completion port. |
| FreeBSD & other OSes | Automatic polling | - | - | Returns `ErrUnsupported` and switches to the 2-second polling pass. |

> [!WARN] FreeBSD polls rather than using kqueue
> The `kqueue` backend builds only on `darwin` because it relies on macOS `O_EVTONLY` so watches never hold files open against unmounts. FreeBSD and other Unix systems fall back to the 2-second polling pass instead of failing at start-up.

If dirty directories temporarily exceed the platform limit, twig watches the head of the set (repository metadata, active file, and neighbours first) and relies on the backstop poll for the tail.

---

## debouncing, bursts & zero-repaint deduplication

Most editors save by creating a temp file, writing, fsyncing, and renaming over the target across ~100 ms; formatters and code generators can rewrite dozens of files back to back. Twig coalesces kernel events in two stages:

1. **Quiet window (`watch-debounce`)**: waits until the filesystem has been quiet for `watch-debounce` ms before firing one refresh. Default is **120 ms** (clamped to `[10, 2000]` ms in [`twig.json`](./09-configuration.md)), sitting just above an editor's save-and-rename cycle.
2. **Continuous-burst flush cap**: when writes never pause, twig forces a refresh after `max(250 ms, 2 × watch-debounce)` so the pane keeps streaming progress instead of stalling until the generator stops.

Two kernel conditions bypass the quiet window and refresh immediately: queue overflows (`IN_Q_OVERFLOW` on Linux or a zero-length IOCP completion on Windows) and watches removed by the kernel when a target disappears.

Refreshes are **single-flight**: signals arriving while `git status` is running coalesce rather than stacking subprocesses. When status returns, twig hashes an **FNV-64a fingerprint** across:

- `.git/index` and `HEAD` stamps,
- each unstaged file's `(size, mtime)` signature, and
- staged path and blob metadata.

If the fingerprint matches the current view (for example, an editor swap file created and deleted, or a build touching an ignored artefact), twig drops the refresh. No diff is recomputed and zero cells are repainted.

---

## polling fallback, self-healing & focus regain

Kernel watchers can look healthy while silently missing events on NFS/SMB mounts, FUSE layers, or virtualised shared folders. Twig pairs the watcher with a backstop poll and health checks:

- **Healthy OS watcher**: backstop poll runs every **10 s** to catch anything past the watch limit or missed by an edge case. The footer stays clean with no badge.
- **Polling mode**: when no OS backend exists, a backend fails, any target fails to register, or the watcher is demoted, polling tightens to **2 s** and the footer shows `polling`.
- **Self-healing demotion**: if a backstop poll catches a real change after **30 s** with no event from a live watcher, twig marks the watcher suspect, switches to 2 s polling, and shows `polling`.
- **Cost-proportional backoff**: both intervals floor at `20 × statusCost` and cap at **1 m**, so a monorepo where `git status` takes 250 ms polls every 5 s instead of hammering disk every 2 s.
- **Focus regain**: focusing the terminal triggers one immediate status refresh, catching commits or edits made while unfocused.

Disable both OS watching and periodic polling with:

```sh title="terminal"
twig --no-watch
```

Or persist `"watch": false` in [`twig.json`](./09-configuration.md). With watching off, press <kbd>r</kbd> to refresh manually.

---

## follow mode

With `"follow": true` (the default whenever live watch is enabled), twig tracks incoming edits automatically while you edit in another split or supervise a tool.

### choosing the file and line

1. **Most recently written file wins**: twig records `(size, mtime)` per working-tree row. When multiple files change in one refresh, follow switches to the newest modification timestamp; ties stay on the current file.
2. **Identity-based line matching**: instead of comparing line numbers (which shift when lines are inserted above), follow compares against its remembered baseline by `(side, text, occurrence)`. Shifted lines are ignored; edited lines and extra identical lines count as new.
3. **Bounded memory**: follow retains at most **8 file baselines** and drops baselines for diffs over **8,000 change rows** (`Additions + Deletions`), so bulk generated rewrites never pin megabytes of old diffs.
4. **Viewport placement**: the cursor lands on the **last newly-changed line**, positioned **one-third down the viewport** so lead-in context stays visible. Additions win over replaced deletions; a brand-new file opens on its first changed line. Horizontal scroll resets to column 0.

### all-changes patching & automatic pauses

- **In-place patching in <kbd>a</kbd>**: patches only the file blocks whose contents changed instead of tearing down and rebuilding the whole virtual document.
- **Safe pauses**: pauses automatically while you are mid-staging, composing a review note, or inside a modal (discard confirmation, commit composer). Baselines stay intact so background edits are not lost.
- **False-alarm revert (`followBack`)**: if an mtime tick (such as `touch` or a save immediately reverted) switches to a file that turns out to have no diff, twig reverts to the file you were reading.

> [!FYI] disabling follow without disabling watch
> Keep `"watch": true` and set `"follow": false` in [`twig.json`](./09-configuration.md) if you want the diff to refresh in ~150 ms and redraw in place without moving the cursor.
