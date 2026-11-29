---
title: syntax highlighting
slug: syntax-highlighting
section: under the hood
order: 10
sha: 6b1e5a8
accent: teal
lead: A 32-bit-state incremental line scanner across 64 languages, painted in CharmTone with zero hot-path allocations.
description: How twig tokenises diff lines, maps 14 token classes to CharmTone, handles embedded languages, and lists all 64 language tables.
art: twig-prune-right
---

Highlighting runs from a built-in scanner inside twig's single binary: no external tools, no grammar files on disk, and no regex engine. Set `"syntax": false` in [`twig.json`](./09-configuration.md) to revert to the plain diff wash, or try it in [the live wasm workbench](landing://#demo).

---

## tokens, not a parse tree

A diff only needs keywords told from identifiers, literals from punctuation, comments from code, and keys from values. Before writing a custom scanner, two existing engines were measured:

| Engine | Footprint | Mid-file resume | Native Go / cgo |
| --- | --- | --- | --- |
| **twig scanner** | **~256 KB** | Yes (32-bit state word) | Pure Go, zero cgo |
| Chroma | 2.18 MB | No (cannot resume mid-file) | Pure Go |
| tree-sitter | 6.7 MB | Incremental parse tree | Requires cgo |

Twig follows the incremental line-state model of Reps, Teitelbaum, and Demers (TOPLAS 1983), the same principle behind VS Code's Monarch tokeniser and `micro`'s highlighter:

- **One 32-bit `State` word** carries everything a line boundary needs: open string rule, triple-quote flag, raw-string delimiter/hash count, doc-comment flag, block-comment nesting depth (up to 7), markup tag state, preprocessor line continuation, open-heredoc flag, and the 4-mode JSX state machine.
- **Zero hot-path allocations**: language tables are plain read-only strings prepared lazily on first use via `sync.Once`. Scanning costs roughly **100 ns per line** (**2.8 µs** for a 28-line terminal screen) and caches per file.
- **32-bit packed tokens**: each token in `syntax.Index` packs into one `uint32` (**12 bits** start offset, **12 bits** length, **8 bits** token class), indexed by `(side, lineNumber)` so one index serves unified, split, and all-changes layouts without per-row metadata.

---

## token classes & charmtone palette

Every language maps onto 14 non-`Plain` token classes (`Plain` inherits the diff row's default wash). Colours come from Charm's CharmTone palette (`charm.land/tone`), checked for contrast across all three diff surfaces:

| Token class | Role | CharmTone colour | Hex |
| --- | --- | --- | --- |
| `Keyword` | Control flow, declarations, directives | Guppy | `#7272FF` |
| `Key` | Object keys, mapping keys, properties, attributes | Guppy | `#7272FF` |
| `Type` | Types, classes, interfaces, PascalCase hints | Salt | `#F7F6FB` |
| `Function` | Function definitions and calls | Sardine | `#4FBEFE` |
| `Boolean` | `true` / `false` literals | Sardine *(bold)* | `#4FBEFE` |
| `String` | Quoted, multi-line, and raw string literals | Yam | `#FFB587` |
| `Number` | Numeric literals | Bok | `#68FFD6` |
| `Constant` | `nil` / `null`, atoms (`:ok`), `$vars`, shouted constants | Bok | `#68FFD6` |
| `Escape` | Escape sequences inside strings | Bok | `#68FFD6` |
| `Tag` | HTML, XML, and JSX element names | Orchid | `#AD6EFF` |
| `Comment` | Ordinary line and block comments | Oyster | `#858392` |
| `Doc` | Doc comments (`///`, `//!`, `/** ... */`) | Oyster | `#858392` |
| `Operator` | Operators | Salmon | `#FF7F90` |
| `Punct` | Brackets, braces, and separators | Zest | `#E8FE96` |

Diff backgrounds sit under token foregrounds without clobbering them:

- **Context rows**: `Pepper`.
- **Additions**: `Spinach` line wash; bold tokens on `Gator` for changed-word highlights.
- **Deletions**: `Toast` line wash; bold tokens on `Steak` for changed-word highlights.

---

## embedded languages & tricky syntax

`Builder` keeps per-side embedded region state alongside the 32-bit line state so multi-language files stay readable across hunk lines:

- **`<script>` and `<style>` blocks**: in HTML, Vue, and Svelte files, `<script>` switches to JavaScript by default or TypeScript when `lang="ts"` / `"tsx"` / `"mts"` / `"cts"` is set; `<style>` switches to CSS (including `scss`, `sass`, `less`, `styl`). The closing tag hands the line back to the host.
- **Template expressions**: HTML, Vue, and Svelte scan `{{ ... }}` mustaches as JavaScript; Vue and Svelte also scan `:attr`, `@attr`, `#attr`, and `v-*` directive attribute values as JavaScript.
- **PHP islands**: `.php` files start in HTML (`phpPageLang`) and switch to the PHP scanner between `<?php` and `?>`.
- **Markdown code fences**: triple backtick or tilde fences switch to the language matching the info tag and return to Markdown at the matching closer.
- **Heredoc FIFO queues**: shell, Ruby, PHP, Perl, and HCL push per-file terminators onto a per-side FIFO queue (up to **8 slots**), handling multiple heredocs opened on one line without inflating shared `Language` tables.
- **Raw strings**: dedicated rules cover Rust (`r"..."`, `r#"..."#`), Swift (`#"..."#`), C# verbatim (`@"..."`) and raw (`"""..."""`), Lua (`[[...]]`), and C++ (`R"delim(...)delim"` with a per-file delimiter side table).
- **Nested block comments**: languages with nesting block comments (Rust, Kotlin, Swift, Scala, Dart, Haskell, Elm, OCaml, Julia, Nix, D, Nim, F#, PureScript) track depth up to **7** so inner `*/` or `-}` closers never end the outer comment early.
- **JSX & regex disambiguation**: JS/JSX and TSX run a 4-mode state machine (`modeJS`, `modeTag`, `modeChildren`, `modeExpr`) sharing JavaScript's "an expression may start here" bit (`stateExpr`) with regex detection, separating `<Component />` from `a < b` and `/regex/` from division.

---

## practical limits & honest non-goals

A fast line scanner trades away full grammar context on purpose and caps pathological inputs so highlighting never stalls a scroll frame:

- **Length & size caps**: lines over **400 bytes** stay plain (skipping minified bundles), and files over **50,000 rows** stay plain. The syntax cache holds at most **16 files**, **8 MiB per file**, and **32 MiB total** (see [architecture & speed](./11-architecture.md)).
- **Filename detection in the TUI**: `diffview` detects language from exact filename and extension. Shebang detection (`#!/usr/bin/env python3`, `node`, `deno`, `bun`, `ruby`, `lua`, `sh`/`bash`/`zsh`/`dash`) exists in `syntax.Detect`, though the TUI does not currently pass a file's first line into `Detect`.
- **Hunk gaps**: a hunk opening inside a multi-line comment or raw string whose opener sits outside the diff stays plain until a closer appears.

> [!FYI] constructs a scanner deliberately leaves plain
> Where an edge case requires a parser or hurts hot-path clarity, twig degrades to plain text rather than wrong colour:
>
> - D's secondary `/+ ... +/` nested block comments (one block pair per table; `/* ... */` is supported)
> - LaTeX `\command` prefixes (comments `%` and `{}` / `[]` structure still highlight)
> - Objective-C `@` prefix on `@interface` / `@property` (the keyword half colours, `@` stays plain)
> - YAML `|` and `>` block scalars
> - Lua levelled `--[==[ ... ]==]` block comments (`--[[ ... ]]` is supported)
> - Svelte `{#if}` control blocks
> - JSX nested inside a `{expression}` block
> - Single-line `<?php ... ?>` tags on one line
> - Fortran doubled-quote (`""` / `''`) string escapes
> - Windows Batch `REM` comments (`::` comments are supported)
> - Crystal `%w(...)` word-list literals

---

## all 64 language tables

`internal/syntax/langs.go` ships 64 language tables (including separate tables for pure PHP code/fences and `.php` HTML pages). Anything outside this list keeps the plain diff wash.

<details>
<summary>complete 64-language reference (extensions, exact filenames, and markdown fence tags)</summary>

| # | Language | Extensions | Exact filenames | Markdown fence tags |
| ---: | --- | --- | --- | --- |
| 1 | `go` | `.go` | - | `go`, `golang` |
| 2 | `rust` | `.rs` | - | `rust` |
| 3 | `python` | `.py`, `.pyi`, `.pyw` | - | `python`, `py` |
| 4 | `javascript` | `.js`, `.jsx`, `.mjs`, `.cjs` | - | `js`, `javascript`, `jsx` |
| 5 | `typescript` | `.ts`, `.mts`, `.cts` | - | `ts`, `typescript` |
| 6 | `tsx` | `.tsx` | - | `tsx` |
| 7 | `c` | `.c`, `.h` | - | `c` |
| 8 | `cpp` | `.cc`, `.cpp`, `.cxx`, `.hpp`, `.hh`, `.hxx`, `.ino` | - | `cpp`, `c++`, `hpp` |
| 9 | `java` | `.java` | - | `java` |
| 10 | `csharp` | `.cs` | - | - |
| 11 | `ruby` | `.rb`, `.rake`, `.gemspec` | `Gemfile`, `Rakefile` | `ruby` |
| 12 | `php` *(code)* | *(embedded in `<?php ... ?>`)* | - | `php` |
| 13 | `php` *(page)* | `.php` | - | - |
| 14 | `shell` | `.sh`, `.bash`, `.zsh`, `.fish`, `.ksh` | `Makefile`, `makefile`, `GNUmakefile`, `Dockerfile`, `Containerfile`, `CMakeLists.txt`, `.gitignore`, `.gitattributes`, `.dockerignore`, `.env`, `.bashrc`, `.zshrc`, `.profile` | `sh`, `bash`, `shell`, `zsh` |
| 15 | `lua` | `.lua` | - | `lua` |
| 16 | `sql` | `.sql` | - | `sql` |
| 17 | `json` | `.json`, `.jsonc`, `.jsonl`, `.ndjson`, `.webmanifest` | - | `json` |
| 18 | `yaml` | `.yml`, `.yaml` | - | `yaml`, `yml` |
| 19 | `toml` | `.toml` | `Cargo.lock` | `toml` |
| 20 | `html` | `.html`, `.htm`, `.xhtml` | - | `html` |
| 21 | `vue` | `.vue`, `.svelte` | - | - |
| 22 | `css` | `.css`, `.scss`, `.sass`, `.less` | - | `css`, `scss` |
| 23 | `xml` | `.xml`, `.plist`, `.svg`, `.xsd`, `.xsl`, `.rss` | - | `xml` |
| 24 | `markdown` | `.md`, `.markdown`, `.mdown` | - | `markdown`, `md` |
| 25 | `kotlin` | `.kt`, `.kts` | - | `kotlin` |
| 26 | `swift` | `.swift` | - | `swift` |
| 27 | `scala` | `.scala`, `.sc` | - | - |
| 28 | `dart` | `.dart` | - | `dart` |
| 29 | `groovy` | `.groovy`, `.gradle`, `.gvy` | - | - |
| 30 | `elixir` | `.ex`, `.exs`, `.eex`, `.heex` | - | `elixir` |
| 31 | `erlang` | `.erl`, `.hrl` | - | `erlang` |
| 32 | `haskell` | `.hs`, `.lhs` | - | `haskell` |
| 33 | `elm` | `.elm` | - | - |
| 34 | `ocaml` | `.ml`, `.mli` | - | `ocaml` |
| 35 | `clojure` | `.clj`, `.cljs`, `.cljc`, `.edn` | - | `clojure` |
| 36 | `zig` | `.zig` | - | `zig` |
| 37 | `r` | `.r` | - | `r` |
| 38 | `julia` | `.jl` | - | `julia` |
| 39 | `perl` | `.pl`, `.pm`, `.t` | - | `perl` |
| 40 | `powershell` | `.ps1`, `.psm1`, `.psd1` | - | `powershell`, `ps1` |
| 41 | `asm` | `.s`, `.asm`, `.nasm` | - | `asm` |
| 42 | `solidity` | `.sol` | - | `solidity` |
| 43 | `proto` | `.proto` | - | `proto` |
| 44 | `graphql` | `.graphql`, `.gql` | - | `graphql` |
| 45 | `hcl` | `.tf`, `.tfvars`, `.hcl`, `.nomad` | - | `hcl`, `terraform` |
| 46 | `nix` | `.nix` | - | `nix` |
| 47 | `ini` | `.ini`, `.cfg`, `.conf`, `.properties` | - | `ini` |
| 48 | `d` | `.d`, `.di` | - | `d` |
| 49 | `nim` | `.nim`, `.nims`, `.nimble` | - | `nim` |
| 50 | `crystal` | `.cr` | - | `crystal`, `cr` |
| 51 | `objc` | `.m`, `.mm` | - | `objc`, `objective-c` |
| 52 | `cuda` | `.cu`, `.cuh` | - | `cuda` |
| 53 | `fortran` | `.f`, `.f90`, `.f95`, `.f03`, `.f08`, `.for` | - | `fortran`, `f90` |
| 54 | `latex` | `.tex`, `.sty`, `.cls` | - | `latex`, `tex` |
| 55 | `verilog` | `.v`, `.sv`, `.svh`, `.vh` | - | `verilog`, `systemverilog` |
| 56 | `awk` | `.awk` | - | `awk` |
| 57 | `tcl` | `.tcl`, `.tk`, `.exp`, `.itcl` | - | `tcl` |
| 58 | `batch` | `.bat`, `.cmd` | - | `batch`, `bat` |
| 59 | `vim` | `.vim` | - | `vim`, `vimscript` |
| 60 | `lisp` | `.scm`, `.lisp`, `.el` | - | `lisp`, `scheme`, `cl`, `elisp` |
| 61 | `fsharp` | `.fs`, `.fsi`, `.fsx` | - | `fsharp`, `f#` |
| 62 | `purescript` | `.purs` | - | `purescript`, `purs` |
| 63 | `raku` | `.raku`, `.rakumod`, `.p6`, `.pl6`, `.pm6` | - | `raku` |
| 64 | `nginx` | - | `nginx.conf` | `nginx` |

</details>

To add a language not listed here, see [adding a syntax language table](./12-development.md).
