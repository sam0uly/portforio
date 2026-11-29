---
title: architecture & speed
slug: architecture
section: under the hood
order: 11
sha: 1d5a4f3
accent: pink
lead: Bounded caches, anchored linear-space Myers, run-length paging, and Fenwick trees keep giant diffs responsive.
description: Inside twig's diff engine, cache budgets, virtual paging, git delegation, and measured benchmarks.
art: fast-swallow
---

Small patches are easy; the hard cases are a 100,000-line generated file, a 400-path merge commit, and a live save inside a monorepo. Twig bounds every stage in both time and memory so none of them stall the terminal.

---

## one status run & byte-bounded caches

One `git status --porcelain=v2` call carries working-tree state along with the index and `HEAD` blob IDs. Twig keys diffs by those content IDs instead of re-running `git diff` on every file switch: moving through the sidebar is a cache lookup, and an unchanged refresh triggers zero repaints (see [live watch & follow](./07-live-watch-follow.md)).

Every cache is bounded by **bytes**, not just entry count, so five 40 MB generated files cannot pin 200 MB of heap:

| Cache | Location | Byte limit | Entry limit |
| --- | --- | ---: | ---: |
| UI `diffCache` | `internal/ui` | **64 MiB** | 128 entries |
| Git `blobCache` | `internal/git` | **256 MiB** | - |
| Git `workCache` | `internal/git` | **64 MiB** | 1,024 entries |
| Git `diffCache` | `internal/git` | **64 MiB** | - |
| Syntax index cache | `internal/ui/components/diffview` | **32 MiB** *(8 MiB / file)* | 16 files |

---

## exact fast paths before myers

Before running Myers, `internal/diff.Generate` handles four exact cases directly:

1. **Binary check**: inspects the first **8,192 bytes** of each side for NUL (`0x00`). Binary files return `"Binary file differs"` immediately.
2. **One side empty**: an added or deleted file becomes a 2-op whole-file plan (`Header` + `Insert` or `Delete`), skipping interning and matching.
3. **Tail growth or shrink**: when the shorter side ends in `\n` and is a byte prefix of the longer side, twig emits an exact tail plan (trailing context lines plus one insert or delete run) in one prefix scan. Append-only logs and growing fixtures never touch Myers.
4. **Disjoint lines**: if interning finds no shared line across a gap, Myers is skipped and the gap emits an exact wholesale replacement.

All four fast paths are exact, producing the same diff rows the full matcher would.

---

## anchors before myers

After trimming identical leading and trailing lines, twig runs a four-stage matcher after Bentley-McIlroy, git's `xdiff`, and patience diff:

1. **Per-process `hash/maphash` interning**: hashes each line once with a random per-process 64-bit seed (blocking adversarial collision inputs) and checks the underlying line bytes on probe so collisions never equate distinct lines.
2. **Unique 64-line block anchors**: above `exactRows` (4,096 lines), matches identical 64-line blocks that occur once on each side and aligns them with a longest increasing subsequence (LIS), breaking large files into small independent gaps.
3. **Linear-space bidirectional Myers**: diffs each gap with Myers' middle-snake divide-and-conquer algorithm in `O(N + M)` memory under an edit-distance cap scaled like git's `xdiff`:

```go title="internal/diff/myers.go"
func myersCap(n, m int) int {
	return max(64, min(maxMyersD, myersBudget/(n+m+1)))
}
```

   with `maxMyersD = 1024` and `myersBudget = 300_000`. Small gaps get exact minimal edit scripts; huge rewrites trip the cap early instead of spending quadratic time.
4. **Patience fallback & hard 2 s budget**: gaps over `myersCap` fall back to unique-line patience anchoring. A hard **2 s** budget per file caps worst-case latency: any region still open at timeout becomes a valid wholesale replacement.

---

## hunk boundary sliding & word diff

### hunk boundary sliding

Raw minimal edit scripts often cut hunks mid-function. After grouping edits with `context`, twig slides each hunk window within half its context allowance (`max(1, (context + 1) / 2)`), travelling exclusively across unchanged context rows so changed rows never move, and picks the highest-scoring boundary:

| Cut boundary | Score |
| --- | ---: |
| Blank line | **3** |
| Dedent (lower indentation than preceding line) | **2** |
| Same indentation | **1** |
| Deeper indentation | **0** |

At least **1** line of trailing context is preserved when available so [`twig --patch`](./08-git-pager-pipes.md) stays compatible with `git apply`.

### word-level (intra-line) diff

Within each hunk, deleted and added rows pair by token similarity instead of row index so shifted lines still highlight exact changed words:

- Lines tokenise into whitespace runs, identifier/word bytes (preserving UTF-8 multi-byte runs), and punctuation.
- Candidate pairs score by **Dice-coefficient token similarity** with a floor of **`>= 0.25`** (plus a `0.1` proportional-diagonal penalty so similar prose lines do not drift sideways).
- Blocks where `nDel × nAdd <= 4096` run **exact DP alignment**; larger blocks fall back to a greedy lookahead window of **16** rows.
- Three bounds cap worst-case work: blocks over **2,000** pair rows are skipped, lines over **1,024 bytes** stay plain (skipping minified files), and an entire pass caps at **150 ms**. Paired lines run through the same interning + Myers matcher at token granularity.

---

## runs, paging & fenwick trees

Large files never allocate a struct per diff row; memory tracks the **viewport**, not the file size.

### run-length plans (`> 4,096` rows)

Above **4,096** rendered rows, twig stores a compact `plan` of run-length operations (`Equal`, `Delete`, `Insert`, `Replace`, `Header`) backed by `int32` line-offset tables into the original source strings and binary-searched prefix sums:

- A 100,000-line addition is **2 ops** (`Header` + `Insert`).
- Viewport rows materialise on demand as you scroll.
- Plans answer reverse lookups (mapping a source line number directly back to its rendered row without walking the file), keeping cursor restores and follow jumps instant.
- Searching a paged file scans the two raw source strings and maps byte offsets back to line numbers.

### virtual `blockDoc` & fenwick trees

Multi-file views and giant single files share `blockDoc` (`internal/ui/components/diffview/document.go`):

- **All-changes (<kbd>a</kbd>)**: streams changed files in **24-file** chunks.
- **Large commits (`> 64` files)**: reads changed paths from tree metadata first so the list appears immediately, then streams diffs in **12-file** chunks.
- **Giant single files (`> 50,000` rows)**: sliced into **2,048-line** blocks.

Each `blockDoc` keeps one **Fenwick tree (`rowIndex`)** per layout mode (unified and split). Appending a block, querying total rows, and locating `(block, offset)` for any screen row run in **`O(log n)`** time. An **LRU window of 4 blocks** holds materialised rows; scrolling away evicts older blocks.

Multi-file chunk builds serialise repository reads on one goroutine while running independent per-file diffs in parallel across every CPU core.

---

## the window comes first & git delegation

Opening a cold repository can take seconds, so twig never blocks its first frame on git: branch label, working-tree status, and commit log launch asynchronously as Bubble Tea commands. The window paints immediately and fills in as results land, and a slow commit load never pulls focus away from the file you are reading.

Git stays the source of truth for repository semantics (ignore rules, rename detection, submodules, and the racy index), driven through machine-readable porcelain rather than libgit2:

- **Partial clones**: blobless clones (`--filter=blob:none`) fetch missing blobs on demand via `git cat-file`. A genuinely missing or corrupt object degrades that single file to a one-line `diff unavailable` band instead of failing the view.
- **Subprocess discipline**: every git call sets `LC_ALL=C` (predictable porcelain regardless of locale) and `GIT_TERMINAL_PROMPT=0` (never hangs waiting on a prompt). Read-only git calls also set `GIT_OPTIONAL_LOCKS=0` so twig never contends with `git commit` or `git rebase` in another terminal.

---

## measured benchmarks

Measured on one laptop (12-core Intel i7-9850H, Go 1.27.3), medians of three runs. Treat the spread as ~20% and compare ratios rather than isolated figures:

| Benchmark | Time | Allocations |
| --- | ---: | ---: |
| 5,000 lines, 400 edits | 12.6 ms | 19,698 |
| The same, paged | **3.04 ms** | **56** |
| 100,000-line addition | **4.68 ms** | **14** |
| 20,000-row repaint | 2.35 ms | 8,300 |
| One scroll step | 0.34 ms | 505 |
| 28 rows of tokens | **2.8 µs** | **0** |
| One row, coloured | 53 µs | 246 |

A 100,000-line addition retains **3.09 MB** for **2.69 MB** of source text, and paging costs roughly a quarter of full row materialisation, which is why twig flips from resident slices to run-length plans above 4,096 rows. Reproduce the engine benchmarks locally with `task bench` (see [development & testing](./12-development.md)).
