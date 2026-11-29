---
title: welcome to twig
slug: ""
section: getting started
order: 1
sha: a3f9c21
accent: pink
lead: A live diff viewer for working trees bigger than your screen.
description: Overview of twig, a live terminal diff viewer and staging tool written in Go.
art: twig-sprout-left
---

**twig** watches your repository while you edit and refreshes in ~150 ms. It pages diffs with millions of rows instead of stalling, stages, commits, and pushes in place, and keeps anchored review notes inline in the diff.

It ships as one ~11 MB static Go binary (`CGO_ENABLED=0`): no `libgit2`, no external highlighters, and no grammar files. A clean tree or an empty commit log grows an interactive pixel bonsai instead of a blank pane.

> [!FYI] try twig in your browser
> Test the cursor, search, split view, and staging keys in [the live wasm workbench](landing://#demo) before installing.

## git does git

twig leaves Git's object model and index semantics to the `git` binary on your `PATH`. Status, rename detection, `.gitignore` rules, attributes, and racy-index handling run through porcelain and plumbing (`git status --porcelain=v2`, `git cat-file`, `git hash-object`, `git update-index`).

- **One status run**: `git status --porcelain=v2` returns index and `HEAD` blob IDs alongside worktree state. Diffs key on content IDs, so unchanged refreshes skip repainting.
- **Blobless partial clones**: `git cat-file` fetches missing blobs on demand. A genuinely absent object degrades to one notice band instead of failing the view.
- **No C dependencies**: calling `git` as a subprocess keeps the binary self-contained, cross-compilable across four operating systems, and insulated from `libgit2` drift.

## why it stays fast

`git` owns repository state; twig computes and renders diffs with its own engine.

| workload | twig | the usual viewer |
| --- | --- | --- |
| a save | ~150 ms, watched, no repaint if nothing changed | manual refresh, or a full re-read |
| 100,000-line file added | 4.7 ms, 14 allocations | seconds, hundreds of thousands |
| 5,000-line rewrite | 12.6 ms (3.0 ms paged) | quadratic on adversarial edits |
| a screen of colour | ~100 ns/line, 2.8 µs/screen, once, cached | re-lexes the file, or colours none |
| idle | 0% CPU | a timer that keeps re-reading |

1. **Anchors before Myers**: identical 64-line blocks that occur once on each side match first; linear-space Myers runs only in the gaps under a cost cap. Tail-only growth and disjoint regions skip matching altogether.
2. **Runs and a Fenwick index**: above 4,096 rows, nothing is stored per row. The diff stays as `Equal`, `Delete`, `Insert`, and `Replace` runs behind a Fenwick prefix tree, materialising only rows near the viewport.
3. **Incremental tokenising**: syntax highlighting scans instead of parsing, carrying one word of state across hunk gaps for 64 built-in language tables (~100 ns a line, cached once per row, in Charm's charmtone palette).

See [architecture & internals](./11-architecture.md) for engine details and benchmarks.

---

## where to start

| chapter | covers |
| --- | --- |
| [installation](./02-installation.md) | `go install`, GitHub Releases binaries, `.deb`/`.rpm`/`.apk` packages, checksums, and source builds |
| [cli & commands](./03-cli-usage.md) | invocations, refs and pathspecs, flags, subcommands, environment variables, and exit codes |
| [keys, views & mouse](./04-navigation-keys.md) | pane layout, keyboard shortcuts, live search, commit composer, mouse copy, and pixel bonsai |
| [staging & discarding](./05-staging-discarding.md) | cursor-scoped staging, `V` ranges, `instant` vs `select` mode, folder staging, safe discard, and undo |
| [review notes](./06-review-notes.md) | inline TUI notes, tags, CLI anchors, drift detection, and `--json` output for scripts and AI agents |
| [git pager & pipes](./08-git-pager-pipes.md) | `twig pager` with `git diff`/`git show`, redirecting patches, and shell composition |
| [configuration](./09-configuration.md) | `twig.json` options, live reload, follow mode, borderless layout, and watchers |
| [architecture & internals](./11-architecture.md) | diff engine, run indexing, 64-language scanner, caches, testing, and benchmarks |
