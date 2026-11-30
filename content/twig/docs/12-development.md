---
title: development & testing
slug: development
section: under the hood
order: 12
sha: f0c4d7a
accent: leaf
lead: Repository map, Taskfile targets, three-layer diff verification, CI size guards, and how to extend twig.
description: Building, testing, benchmarking, adding syntax tables, editing docs, and releasing twig.
art: bonsai-pine-sakura
---

Pure Go, zero cgo, a 12 MiB binary ceiling, and `Taskfile.yml` covering builds, tests, benchmarks, and the documentation site in one repository.

---

## repository layout

| Path | Responsibility |
| --- | --- |
| `cmd/` | Cobra + Fang CLI entry point, flags, `twig log`, `twig pager`, `twig notes`, non-TTY patch output. |
| `internal/diff/` | Anchored linear-space Myers engine, hunk sliding, word-level diff, unified patch parser, and paged run-length plans. |
| `internal/syntax/` | 64-bit-state incremental line scanner, packed `Index`, and the 68 language tables in `langs.go`. |
| `internal/stage/` | Line, hunk, range, and file selection plus content reconstruction for staging and discard without patches. |
| `internal/git/` | Git porcelain runner, byte-bounded blob/worktree caches, watch-target discovery, and `hash-object` / `update-index` writes. |
| `internal/watch/` | Targeted non-recursive OS watchers (`inotify`, `kqueue`, IOCP `ReadDirectoryChangesW`) and debounce loop. |
| `internal/notes/` | Review note storage (`.git/twig-notes.json`), anchor parsing, and drift detection. |
| `internal/config/` | `twig.json` discovery, validation/clamping, and atomic temp-file saves. |
| `internal/output/` | Plain and ANSI-coloured unified patch formatting plus ANSI stripping. |
| `internal/ui/` | Bubble Tea v2 root model, live watch/follow logic, CharmTone styles, virtual `blockDoc` diff viewport, file list, composer, search bar, and pixel bonsai playground. |
| `site/` | Marketing site, [the live wasm workbench](landing://#demo) (`_wasm/`), Elm 0.19.2 + Tailwind CSS v4 frontend, and Markdown docs (`docs/` compiled via `_docs/`). |

---

## `Taskfile.yml` commands

| Command | What it runs |
| --- | --- |
| `task` | Trimmed, stripped release build (`-trimpath -ldflags "-s -w ..."`) with git version & commit stamped into `./twig`. |
| `task run` | Launches twig interactively against the current repository (`go run .`). |
| `task run:staged` | Launches twig in `--staged` mode. |
| `task run:log` | Launches twig directly in `twig log` commit-browser mode. |
| `task test` | Runs the full test suite with the race detector (`go test -race -count 1 ./...`). |
| `task bench` | Runs diff engine benchmarks with memory reporting (`go test -bench . -benchmem ./internal/diff/`). |
| `task vet` | Runs `go vet ./...`. |
| `task fmt` | Formats all Go files with `gofumpt -w .` and `gofmt -w .`. |
| `task lint` | Runs `golangci-lint run`. |
| `task build:debug` | Builds an unstripped binary with `-gcflags "all=-N -l"` for Delve debugging. |
| `task build:all` | Cross-compiles every release target via `goreleaser build --snapshot --clean`. |
| `task site:dev` | Starts the Elm + Tailwind CSS v4 + docs dev server with live reload (`node site/dev.mjs`). |
| `task site:build` | Builds the complete static site, WASM bundle, and docs into `site/dist/`. |
| `task site:debug` | Runs the site dev server with Elm's time-travel debugger enabled (`--debug`). |
| `task clean` | Removes `dist/`, `./twig`, and `debug.log`. |

---

## testing strategy

Diff engines and incremental lexers fail quietly (off-by-one byte slices, split UTF-8 runes, a dropped state bit across lines). Both engines are tested across four layers:

1. **Corpus invariants (~1,000 generated pairs)**: checks that every word-diff span sits on valid UTF-8 rune boundaries, line pairing forms a partial bijection, pairings preserve order, and diffing `(A, B)` vs `(B, A)` is symmetric under swap.
2. **Golden snapshots**: pin the exact rendered row and span layout for tricky real-world diffs. Regenerate intentional layout changes with:

```sh title="terminal"
go test ./internal/diff -update
```

3. **Edit oracle**: constructs files by applying known edits and verifies the engine recovers them with zero missed changes and zero cross-paired lines.
4. **Syntax lexer verification**: asserts that every emitted token span sits strictly inside its source line with no overlap, verifies line-by-line tokenising matches single-pass tokenising (catching lost state bits across line boundaries), and exercises edge cases with Go fuzzing.

---

## ci & release guards

`.github/workflows/ci.yml` and `.goreleaser.yaml` run on every pull request and push to `main`:

- **Formatting & module tidiness**: `gofmt` cleanliness (`gofumpt` locally via `task fmt`) and zero diff after `go mod tidy`.
- **Cross-platform `go vet` & race tests**: `go vet ./...` across Linux, `darwin/arm64`, `windows/amd64`, and `freebsd/amd64`; `go test -race -count=1 ./...` on Ubuntu and macOS.
- **12 MiB binary size guard**: trimmed, stripped release build (`CGO_ENABLED=0`) fails CI above **12,582,912 bytes** (12 MiB).
- **60-module dependency ceiling**: `go list -m all` must stay at **<= 60** Go modules.
- **GoReleaser snapshot check**: every branch runs a snapshot build so a broken `.goreleaser.yaml` fails before a tag is pushed.
- **Tagged `v*` releases**: signed semver tags publish cross-compiled archives (`linux`, `darwin`, `windows`, `freebsd` on `amd64`/`arm64`), Linux packages (`.deb`, `.rpm`, `.apk`), SHA-256 `checksums.txt`, and GitHub build provenance attestations.

---

## adding a syntax language table

Because highlighting is table-driven (see [syntax highlighting](./10-syntax-highlighting.md)), adding a language touches two places:

1. **Define the table in `internal/syntax/langs.go`**: add a `&Language{...}` entry with comment markers, string delimiters, reserved words, and structural flags (`Nest`, `Raw`, `Heredoc`, `NoCase`, `KeySep`, etc.), append it to `languages` in detection order, and add any Markdown code-fence aliases in `fenceTag`.
2. **Add a sample fixture in `internal/syntax/testdata/`**: tests automatically check invariants and line-by-line equivalence against every fixture.

Each table adds roughly **2 KB** of read-only string data and pays **zero start-up cost** because `Language` builds its lookup maps lazily via `sync.Once` on first encounter.

> [!FYI] word-count guard
> `syntax.Words()` totals reserved words across all 68 tables and is watched by a size test. Keep keyword, type, and constant lists focused on words a reader needs in a diff rather than pasting entire standard libraries.

---

## editing these docs

Chapters live as numbered Markdown files under `site/docs/` (`01-introduction.md` through `12-development.md`) with YAML frontmatter, GFM tables, `<kbd>` keycaps, Twig-native callouts (`[!FYI]`, `[!TODO]`, `[!WARN]`, `[!ERROR]`), and titled fenced code blocks.

Both `task site:dev` and `task site:build` compile `site/docs/*.md` via `site/_docs` into `site/dist/docs/`:

- Saving any Markdown file during `task site:dev` triggers an automatic rebuild and live browser reload.
- Fenced code blocks in docs are highlighted by twig's own `internal/syntax` package, the exact same 68-language scanner used in the terminal and [the live wasm workbench](landing://#demo).

---

## acknowledgements & licence

Built on the [Charm](https://charm.land) ecosystem (**Bubble Tea v2**, **Bubbles v2**, **Lip Gloss v2**, **ultraviolet**, **harmonica**, **fang**, and **tone** / CharmTone) and **Task** for builds.

The incremental syntax scanner follows `micro`'s line-state model; heredoc terminator tracking borrows from Vim's `\z(` external matches and tree-sitter's external scanners; JSX expression disambiguation follows TypeScript's parser rule.

Twig is released under the **Apache License, Version 2.0**. See `LICENSE` in the repository root.
