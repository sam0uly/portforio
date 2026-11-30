---
title: syntax highlighting
slug: syntax-highlighting
section: under the hood
order: 10
sha: 6b1e5a8
accent: teal
lead: A 64-bit-state incremental line scanner across 68 languages, painted in CharmTone with zero hot-path allocations.
description: How twig tokenises diff lines, maps 14 token classes to CharmTone, handles embedded languages and interpolations, lists all 68 language tables, and documents every engine upgrade and fix.
art: twig-prune-right
---

Highlighting runs from a built-in scanner inside twig's single binary: no external tools, no grammar files on disk, and no regex engine. Set `"syntax": false` in [`twig.json`](./09-configuration.md) to revert to the plain diff wash, try it in [the live wasm workbench](landing://#demo), or pipe coloured diffs from the shell with `twig --color always --patch | less -R`.

---

## tokens, not a parse tree

A diff only needs keywords told from identifiers, literals from punctuation, comments from code, and keys from values. Before writing a custom scanner, two existing engines were measured:

| Engine           | Footprint   | Mid-file resume             | Native Go / cgo   |
| ---------------- | ----------- | --------------------------- | ----------------- |
| **twig scanner** | **~256 KB** | Yes (64-bit state word)     | Pure Go, zero cgo |
| Chroma           | 2.18 MB     | No (cannot resume mid-file) | Pure Go           |
| tree-sitter      | 6.7 MB      | Incremental parse tree      | Requires cgo      |

Twig follows the incremental line-state model of Reps, Teitelbaum, and Demers (TOPLAS 1983), the same principle behind VS Code's Monarch tokeniser and `micro`'s highlighter:

- **One 64-bit `State` word** carries everything a line boundary needs at zero extra per-row RAM (it only lives while scanning a file, never stored per line): open string rule, triple-quote flag, raw-string delimiter/hash/quote count, multi-dollar interpolation level, multiline string interpolation nesting depth, doc-comment flag, primary and secondary block-comment nesting depth (up to 7), YAML indented block-scalar level, markup tag and CDATA state, preprocessor line continuation, open-heredoc flag, and a 4-mode JSX state machine with a 2-frame return stack for JSX nested inside `{expressions}`.
- **Zero hot-path allocations**: language tables are plain read-only strings prepared lazily on first use via `sync.Once`. Scanning a line allocates zero bytes, and painting in the diff viewer uses precomputed ANSI colour wrappers with a single forward pass over each line's tokens.
- **32-bit packed tokens**: each token in `syntax.Index` packs into one `uint32` (**12 bits** start offset, **12 bits** length, **8 bits** token class), indexed by `(side, lineNumber)` so one index serves unified, split, and all-changes layouts without per-row metadata.

---

## token classes & charmtone palette

Every language maps onto 14 non-`Plain` token classes (`Plain` inherits the diff row's default wash). Colours come from Charm's CharmTone palette (`charm.land/tone`), checked for contrast across all three diff surfaces:

| Token class | Role                                                                                                            | CharmTone colour | Hex       |
| ----------- | --------------------------------------------------------------------------------------------------------------- | ---------------- | --------- |
| `Keyword`   | Control flow, declarations, directives, CSS `@at-rules`, LaTeX `\commands`                                      | Guppy            | `#7272FF` |
| `Key`       | Object keys, mapping keys, CSS properties, markup attributes                                                    | Guppy            | `#7272FF` |
| `Type`      | Types, classes, interfaces, package-qualified types                                                             | Salt             | `#F7F6FB` |
| `Function`  | Function definitions, calls, and Rust macros (`println!`)                                                       | Sardine          | `#4FBEFE` |
| `Boolean`   | `true` / `false` (and PowerShell `$true` / `$false`) literals                                                   | Sardine _(bold)_ | `#4FBEFE` |
| `String`    | Quoted, multi-line, raw, byte/C-string, and YAML block-scalar literals                                          | Yam              | `#FFB587` |
| `Number`    | Numeric literals, type suffixes (`100u64`), C++ digit separators (`1'000`), CSS units (`12px`)                  | Bok              | `#68FFD6` |
| `Constant`  | `nil` / `null`, atoms (`:ok`), `$vars`, CSS `#hex` / `--vars`, shouted constants                                | Bok              | `#68FFD6` |
| `Escape`    | Full escape sequences (`\n`, `\xHH`, `\uHHHH`, `\UHHHHHHHH`, `\u{...}`, `\033`, `''`) and format specs (`:.2f`) | Bok              | `#68FFD6` |
| `Tag`       | HTML, XML, and JSX element names, decorators (`@pytest.mark.skip`), Rust lifetimes (`'a`) and `#[attr]` markers | Orchid           | `#AD6EFF` |
| `Comment`   | Ordinary line and block comments (including D `/+ +/` and Lua `--[==[`)                                         | Oyster           | `#858392` |
| `Doc`       | Doc comments (`///`, `//!`, `/** ... */`, `{- ... -}`)                                                          | Oyster           | `#858392` |
| `Operator`  | Operators                                                                                                       | Salmon           | `#FF7F90` |
| `Punct`     | Brackets, braces, separators, and interpolation delimiters (`${`, `#{`, `\(`)                                   | Zest             | `#E8FE96` |

Diff backgrounds sit under token foregrounds without clobbering them:

- **Context rows**: `Pepper`.
- **Additions**: `Spinach` line wash; bold tokens on `Gator` for changed-word highlights.
- **Deletions**: `Toast` line wash; bold tokens on `Steak` for changed-word highlights.

---

## embedded languages & tricky syntax

`Builder` (the stateful file-level tokeniser that walks a diff line by line) keeps per-side embedded region state alongside the 64-bit line state so multi-language files stay readable across hunk lines:

- **`<script>` and `<style>` blocks**: in HTML, Vue, and Svelte files, `<script>` switches to JavaScript by default, TypeScript when `lang="ts"` / `"tsx"` / `"mts"` / `"cts"` or `type="text/typescript"` is set, and JSON when `type="application/json"` / `"application/ld+json"` / `"importmap"` is set; `<style>` switches to CSS (including `scss`, `sass`, `less`, `styl`). Single-line embeds (`<style>.a { color: red }</style>`), multiple embeds on one line, and closing lines with code before `</script>` all highlight cleanly, while commented-out tags (`<!-- <script> -->`) and quoted `>` / `/>` inside attributes never falsely trigger or close a region.
- **Template expressions**: HTML and Vue scan `{{ ... }}` mustaches as JavaScript; Vue also scans `:attr`, `@attr`, `#attr`, and `v-*` directive attribute values as JavaScript; Svelte has its own dedicated table scanning single-brace `{count + 1}` text expressions, `disabled={loading}` / `{id}` attribute expressions, and `{#if}` / `{:else}` / `{/if}` / `{@html}` control blocks.
- **PHP islands**: `.php` files start in HTML (`phpPageLang`) and switch to the PHP scanner inside both `<?php ... ?>` and short-echo `<?= ... ?>` tags (single-line, multi-island, or multi-line), while ignoring `?>` inside PHP quoted strings, block comments, and heredocs.
- **Markdown code fences & safe emphasis**: triple backtick or tilde fences switch to the language matching the info tag (with full heredoc tracking inside fenced shell/Ruby/PHP blocks!) and return to Markdown at the matching closer. Inline `**bold**`, `*italic*`, `__bold__`, and `_italic_` only highlight when properly bounded, so `snake_case_names`, bullet lists (`* item`), and multiplication (`2 * 3`) stay clean.
- **String interpolations (single-line & multi-line)**: JS/TS template literals (`` `${expr}` ``), Python f-strings (`f"{x:.2f}"` with `{{`/`}}` escapes), C# interpolated / verbatim / multi-dollar raw strings (`$"{x}"`, `$@"..."`, `$$"""{{x}}"""`), Ruby/Crystal/Elixir (`#{expr}`), Swift (`\(expr)`), Shell/Dockerfile/PowerShell (`${VAR}`, `$(cmd)`, `$var`), PHP/Perl/Kotlin/Dart/Groovy (`$var`, `${expr}`), and Nix (`''${expr}''`) all highlight real code inside the interpolation, even when the expression spans multiple lines.
- **Heredoc FIFO queues**: shell, Ruby, PHP, Perl, and HCL push per-file terminators onto a per-side FIFO queue (up to **8 slots**), supporting spaces after `<<` (`cat << EOF`, `cat <<- 'EOF'`), leading underscores (`<<_EOF`), Windows CRLF endings, multiple heredocs on one line, and live interpolation inside unquoted heredoc bodies while keeping single-quoted/escaped heredocs raw.
- **Raw strings & special literals**: Rust `r"..."`/`r#"..."#`/`br#"..."#`/`cr#"..."#`/`b"..."`/`c"..."`/`b'x'`, Python `r`/`f`/`b`/`u`/`rf`/`rb` strings, Swift `#"..."#`, C# `@"..."` and 3+-quote `""""...""""`, Lua `[==[...]==]`, C++ `R"delim(...)delim"` and `1'000'000` digit separators, SQL/Fortran/YAML/PowerShell doubled-quote escapes (`'it''s'`), YAML `|` / `>` indented block scalars, and XML `<![CDATA[...]]>`.
- **Nested & secondary block comments**: nesting languages (Rust, Kotlin, Swift, Scala, Dart, Haskell, Elm, OCaml, Julia, Nix, D, Nim, F#, PureScript) track depth up to **7**, D also nests secondary `/+ ... +/` comments, and Lua tracks levelled `--[==[ ... ]==]` block comments.
- **JSX & regex disambiguation**: JS/JSX and TSX run a 4-mode state machine (`modeJS`, `modeTag`, `modeChildren`, `modeExpr`) with 4-bit nesting depth (up to 15), a 2-frame return stack for JSX nested inside `{expressions}` and prop values, `//` and `/* ... */` comments inside tags, multiline string attributes, TypeScript generic JSX tags (`<List<() => void> />`), and line-comment preservation of the "expression may start here" flag so `return <div />` and `const re = // note\n /foo/g` both highlight accurately.

---

## practical limits & honest non-goals

A fast line scanner trades away full type-checked AST context on purpose and caps pathological inputs so highlighting never stalls a scroll frame:

- **Length & size caps**: lines over **2,048 bytes** stay plain (skipping minified bundles while covering long HTML, SQL, JSX, and struct-tag lines well inside the 4,095-byte packed token cap). Single files over **50,000 rows** switch automatically to **windowed highlighting** (512-line chunks warmed by a 128-line lookback) instead of dropping colour, and aggregate commits check each file segment's own size so one giant lockfile never disables syntax highlighting for the small code files beside it. The syntax cache holds at most **16 entries**, **8 MiB per entry**, and **32 MiB total** (see [architecture & speed](./11-architecture.md)).
- **Shebang detection everywhere**: the TUI diff viewer, the CLI `--color always --patch` renderer, the docs compiler, and the browser WASM workbench all fall back to line-1 shebang detection (`python`, `node`/`deno`/`bun`, `ts-node`/`tsx`, `ruby`, `lua`/`luajit`, `perl`, `php`, `awk`/`gawk`/`mawk`, `pwsh`, `elixir`, `julia`, `Rscript`, `crystal`, `raku`, `tclsh`/`wish`, and `sh`/`bash`/`zsh`/`dash`/`fish`/`ksh`/`ash`/`mksh`) for extensionless scripts.
- **Hunk gaps**: paged diffs fast-forward scanner state across skipped source lines between hunks (up to 4,096 lines) so mid-comment and mid-string hunks stay accurate; small resident diffs without full-file context reset scanner state across hunk boundaries so an unclosed block in an earlier hunk never bleeds into a later hunk.

> [!FYI] constructs a scanner still deliberately leaves plain
> Where an edge case needs a full grammar parser or type checker, twig degrades cleanly to plain text rather than guessing wrong:
>
> - Windows Batch `REM` comments (`::` comments are supported)
> - Crystal `%w(...)` / Ruby `%q[...]` arbitrary-delimiter percent literals
> - Semantic symbol classification that requires cross-file type resolution (such as telling a lowercase type alias from a variable without a declaration keyword)

---

## all 68 language tables

`internal/syntax/langs.go` ships **68 language tables** (including separate tables for pure PHP code/fences vs `.php` HTML pages, Vue vs Svelte components, and dedicated Dockerfile, Makefile, and CMake tables). Anything outside this list keeps the plain diff wash.

<details>
<summary>complete 68-language reference (extensions, exact filenames, and markdown fence tags)</summary>

|   # | Language       | Extensions                                             | Exact filenames                                                                          | Markdown fence tags                                                                  |
| --: | -------------- | ------------------------------------------------------ | ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
|   1 | `go`           | `.go`                                                  | -                                                                                        | `go`, `golang`                                                                       |
|   2 | `rust`         | `.rs`                                                  | -                                                                                        | `rust`, `rs`                                                                         |
|   3 | `python`       | `.py`, `.pyi`, `.pyw`                                  | -                                                                                        | `python`, `py`                                                                       |
|   4 | `javascript`   | `.js`, `.jsx`, `.mjs`, `.cjs`                          | -                                                                                        | `js`, `javascript`, `jsx`, `mjs`, `cjs`                                              |
|   5 | `typescript`   | `.ts`, `.mts`, `.cts`                                  | -                                                                                        | `ts`, `typescript`, `mts`, `cts`                                                     |
|   6 | `tsx`          | `.tsx`                                                 | -                                                                                        | `tsx`                                                                                |
|   7 | `c`            | `.c`, `.h`                                             | -                                                                                        | `c`, `h`                                                                             |
|   8 | `cpp`          | `.cc`, `.cpp`, `.cxx`, `.hpp`, `.hh`, `.hxx`, `.ino`   | -                                                                                        | `cpp`, `c++`, `cc`, `cxx`, `hpp`                                                     |
|   9 | `java`         | `.java`                                                | -                                                                                        | `java`                                                                               |
|  10 | `csharp`       | `.cs`                                                  | -                                                                                        | `cs`, `csharp`, `c#`                                                                 |
|  11 | `ruby`         | `.rb`, `.rake`, `.gemspec`                             | `Gemfile`, `Rakefile`                                                                    | `ruby`, `rb`, `rake`                                                                 |
|  12 | `php` _(code)_ | (embedded in `<?php ... ?>` / `<?= ... ?>`)            | -                                                                                        | `php`                                                                                |
|  13 | `php` _(page)_ | `.php`                                                 | -                                                                                        | -                                                                                    |
|  14 | `shell`        | `.sh`, `.bash`, `.zsh`, `.fish`, `.ksh`                | `.gitignore`, `.gitattributes`, `.dockerignore`, `.env`, `.bashrc`, `.zshrc`, `.profile` | `sh`, `bash`, `shell`, `zsh`, `fish`, `ksh`, `console`, `dotenv`, `env`, `gitignore` |
|  15 | `dockerfile`   | `.dockerfile`                                          | `Dockerfile`, `Containerfile`, `Dockerfile.*`, `Containerfile.*`                         | `dockerfile`, `docker`                                                               |
|  16 | `makefile`     | `.mk`, `.mak`                                          | `Makefile`, `makefile`, `GNUmakefile`                                                    | `makefile`, `make`, `mk`                                                             |
|  17 | `cmake`        | `.cmake`                                               | `CMakeLists.txt`                                                                         | `cmake`                                                                              |
|  18 | `lua`          | `.lua`                                                 | -                                                                                        | `lua`                                                                                |
|  19 | `sql`          | `.sql`                                                 | -                                                                                        | `sql`                                                                                |
|  20 | `json`         | `.json`, `.jsonc`, `.jsonl`, `.ndjson`, `.webmanifest` | -                                                                                        | `json`, `jsonc`, `jsonl`, `ndjson`                                                   |
|  21 | `yaml`         | `.yml`, `.yaml`                                        | -                                                                                        | `yaml`, `yml`                                                                        |
|  22 | `toml`         | `.toml`                                                | `Cargo.lock`                                                                             | `toml`                                                                               |
|  23 | `html`         | `.html`, `.htm`, `.xhtml`                              | -                                                                                        | `html`, `htm`                                                                        |
|  24 | `vue`          | `.vue`                                                 | -                                                                                        | `vue`                                                                                |
|  25 | `svelte`       | `.svelte`                                              | -                                                                                        | `svelte`                                                                             |
|  26 | `css`          | `.css`, `.scss`, `.sass`, `.less`                      | -                                                                                        | `css`, `scss`, `sass`, `less`                                                        |
|  27 | `xml`          | `.xml`, `.plist`, `.svg`, `.xsd`, `.xsl`, `.rss`       | -                                                                                        | `xml`, `svg`                                                                         |
|  28 | `markdown`     | `.md`, `.markdown`, `.mdown`                           | -                                                                                        | `markdown`, `md`                                                                     |
|  29 | `kotlin`       | `.kt`, `.kts`                                          | -                                                                                        | `kotlin`, `kt`                                                                       |
|  30 | `swift`        | `.swift`                                               | -                                                                                        | `swift`                                                                              |
|  31 | `scala`        | `.scala`, `.sc`                                        | -                                                                                        | `scala`                                                                              |
|  32 | `dart`         | `.dart`                                                | -                                                                                        | `dart`                                                                               |
|  33 | `groovy`       | `.groovy`, `.gradle`, `.gvy`                           | -                                                                                        | `groovy`, `gradle`                                                                   |
|  34 | `elixir`       | `.ex`, `.exs`, `.eex`, `.heex`                         | -                                                                                        | `elixir`, `ex`, `exs`                                                                |
|  35 | `erlang`       | `.erl`, `.hrl`                                         | -                                                                                        | `erlang`, `erl`                                                                      |
|  36 | `haskell`      | `.hs`, `.lhs`                                          | -                                                                                        | `haskell`, `hs`                                                                      |
|  37 | `elm`          | `.elm`                                                 | -                                                                                        | `elm`                                                                                |
|  38 | `ocaml`        | `.ml`, `.mli`                                          | -                                                                                        | `ocaml`, `ml`                                                                        |
|  39 | `clojure`      | `.clj`, `.cljs`, `.cljc`, `.edn`                       | -                                                                                        | `clojure`, `clj`                                                                     |
|  40 | `zig`          | `.zig`                                                 | -                                                                                        | `zig`                                                                                |
|  41 | `r`            | `.r`                                                   | -                                                                                        | `r`                                                                                  |
|  42 | `julia`        | `.jl`                                                  | -                                                                                        | `julia`, `jl`                                                                        |
|  43 | `perl`         | `.pl`, `.pm`, `.t`                                     | -                                                                                        | `perl`, `pl`                                                                         |
|  44 | `powershell`   | `.ps1`, `.psm1`, `.psd1`                               | -                                                                                        | `powershell`, `ps1`, `pwsh`                                                          |
|  45 | `asm`          | `.s`, `.asm`, `.nasm`                                  | -                                                                                        | `asm`, `nasm`                                                                        |
|  46 | `solidity`     | `.sol`                                                 | -                                                                                        | `solidity`, `sol`                                                                    |
|  47 | `proto`        | `.proto`                                               | -                                                                                        | `proto`, `protobuf`                                                                  |
|  48 | `graphql`      | `.graphql`, `.gql`                                     | -                                                                                        | `graphql`, `gql`                                                                     |
|  49 | `hcl`          | `.tf`, `.tfvars`, `.hcl`, `.nomad`                     | -                                                                                        | `hcl`, `terraform`, `tf`                                                             |
|  50 | `nix`          | `.nix`                                                 | -                                                                                        | `nix`                                                                                |
|  51 | `ini`          | `.ini`, `.cfg`, `.conf`, `.properties`                 | -                                                                                        | `ini`, `conf`, `cfg`, `properties`, `gitconfig`                                      |
|  52 | `d`            | `.d`, `.di`                                            | -                                                                                        | `d`, `di`                                                                            |
|  53 | `nim`          | `.nim`, `.nims`, `.nimble`                             | -                                                                                        | `nim`                                                                                |
|  54 | `crystal`      | `.cr`                                                  | -                                                                                        | `crystal`, `cr`                                                                      |
|  55 | `objc`         | `.m`, `.mm`                                            | -                                                                                        | `objc`, `objective-c`                                                                |
|  56 | `cuda`         | `.cu`, `.cuh`                                          | -                                                                                        | `cuda`, `cu`, `cuh`                                                                  |
|  57 | `fortran`      | `.f`, `.f90`, `.f95`, `.f03`, `.f08`, `.for`           | -                                                                                        | `fortran`, `f90`, `f95`                                                              |
|  58 | `latex`        | `.tex`, `.sty`, `.cls`                                 | -                                                                                        | `latex`, `tex`                                                                       |
|  59 | `verilog`      | `.v`, `.sv`, `.svh`, `.vh`                             | -                                                                                        | `verilog`, `systemverilog`, `sv`, `svh`                                              |
|  60 | `awk`          | `.awk`                                                 | -                                                                                        | `awk`                                                                                |
|  61 | `tcl`          | `.tcl`, `.tk`, `.exp`, `.itcl`                         | -                                                                                        | `tcl`                                                                                |
|  62 | `batch`        | `.bat`, `.cmd`                                         | -                                                                                        | `batch`, `bat`, `cmd`                                                                |
|  63 | `vim`          | `.vim`                                                 | -                                                                                        | `vim`, `vimscript`                                                                   |
|  64 | `lisp`         | `.scm`, `.lisp`, `.el`                                 | -                                                                                        | `lisp`, `scheme`, `scm`, `cl`, `el`, `elisp`                                         |
|  65 | `fsharp`       | `.fs`, `.fsi`, `.fsx`                                  | -                                                                                        | `fsharp`, `f#`, `fs`                                                                 |
|  66 | `purescript`   | `.purs`                                                | -                                                                                        | `purescript`, `purs`                                                                 |
|  67 | `raku`         | `.raku`, `.rakumod`, `.p6`, `.pl6`, `.pm6`             | -                                                                                        | `raku`                                                                               |
|  68 | `nginx`        | -                                                      | `nginx.conf`                                                                             | `nginx`                                                                              |

</details>

To add a language not listed here, see [adding a syntax language table](./12-development.md).

---

## changelog

Below is a plain-English record of the major syntax-highlighting overhaul: every bug that was found, every new capability added, and how each fix works.

### core scanner & state architecture

- **Upgraded `State` (the per-line carry-over word) from 32 bits to 64 bits**
  - _Why it was needed:_ the old 32-bit state had completely run out of bits, which forced JSX nesting to cap out at 3 levels, dropped JSX context when a multiline comment or template string opened inside `{expr}`, and left no room for YAML block scalars, secondary comments, or multiline string interpolations.
  - _How it was built:_ widened `State` to a 64-bit integer. Because `State` only lives on the stack while scanning a file and is never stored per row, memory usage stayed identical while unlocking 15 levels of JSX nesting, a 2-frame return stack for JSX inside `{expressions}`, secondary block comments, YAML block-scalar indentation tracking, and multiline interpolation tracking.

- **Fixed hunk-gap bleeding and mid-file state loss**
  - _The bug:_ when a diff jumped between two hunks (skipping untouched lines in between), an unclosed `/*` comment or raw string in hunk 1 bled straight into hunk 2 and painted real code as a comment. Meanwhile, in large paged diffs that _do_ have the underlying file available, jumping into the middle of an existing block comment painted it as plain code.
  - _The fix:_ added `Builder.Reset` (which clears both sides' open state) and `Builder.SkipOld` / `Builder.SkipNew` / `Builder.SkipContext` (which advance scanner state through skipped lines without storing tokens). In `diffview`'s `buildIndex` (the function that builds a file's token index), paged diffs now fast-forward up to 4,096 skipped source lines via `File.SourceLine` (which reads any line of the old or new file on demand) to keep exact mid-file state, while small resident diffs reset cleanly across hunk headers so nothing bleeds across gaps.

- **Fixed `Builder.Context` and `Builder.SkipContext` silently sharing mismatched embed state**
  - _The bug:_ `Builder.Context` (the method that tokenises an unchanged diff line shared by both sides of a file) checks whether the old side and new side are in the same state so it can scan the line once instead of twice. Previously it compared the embedded-region state _after_ scanning the old side had already modified it. If the old side started inside `<script>` and closed it on that line, its post-scan state became empty, accidentally matching the new side's empty state and skipping the new side's scan, copying JS tokens onto an HTML line.
  - _The fix:_ snapshot both sides' embedded-region and heredoc state _before_ scanning the old side, and only share tokens when the pre-scan states truly match.

- **Removed unreachable dead code from the hot loops**
  - _The issue:_ `lineJS` (the main code scanner) still carried an unreachable HTML tag branch even though all markup languages route to `lineMarkup` (the dedicated HTML/XML/Vue/Svelte scanner), and `lineMarkup` carried a dozen unused local variables for features no markup language uses.
  - _The fix:_ stripped the unreachable markup code out of `lineJS` and trimmed `lineMarkup` down to only the locals markup languages actually need.

---

### bug fixes across languages & constructs

- **JSX nesting, JSX inside `{expressions}`, tag comments, multiline attributes, and arrow generics**
  - _The bugs:_ closing an inner JSX tag (`<span>hi</span>` inside `<div>`) miscalculated depth and broke outer text mode; opening JSX inside `{items.map(x => <li />)}` or prop values (`footer={<Button />}`) couldn't return to the enclosing expression; `return <div />` failed because `return` wasn't recognised as allowing an expression after it; `//` and `/* ... */` comments inside JSX tags highlighted comment words as attribute keys; multiline quoted JSX attributes lost their string state; and TypeScript generic components with arrow functions (`<List<() => void> />`) closed the generic list early on the `>` inside `=>`.
  - _The fixes:_ fixed element depth counting in `openTag` (the helper that parses a JSX `<Tag>` opener), added a 2-frame return stack popped by `popElement` (the helper that closes an element and restores its parent mode), taught `exprOKAt` / `exprOKAfter` (the expression-position checks) about keywords like `return`/`yield`/`await`/`throw`/`case`, added full line/block comment and multiline string handling to `lineTag` (the JSX attribute scanner), preserved JSX state across multiline comments/strings inside `{expr}`, and taught `matchJSXGeneric` (the generic type-argument matcher) to skip quoted strings and `=>` arrows.

- **Line comments wiping next-line regex and JSX detection**
  - _The bug:_ writing `const re = // note` followed by `/foo/g` on the next line (or putting a comment-only line between `=` and `/foo/g`) cleared the "expression can start here" flag, making `/foo/g` look like division instead of a regex literal. Similarly, `}` was accepted before a regex on the same line but not across a line break (`if (x) {}\n/re/g`).
  - _The fix:_ line comments now preserve the expression flag across comment-only lines, compute it from the code before a trailing comment (`src[:i]`), and `exprOKAfter` now treats `}` consistently with `exprOKAt`.

- **Embedded regions (`<script>`, `<style>`, `<?php`, `<?=`, Markdown fences)**
  - _The bugs:_ commented-out tags like `<!-- <script> -->` still opened a JS embed; single-line embeds like `<p><?php echo $a; ?> <?php echo $b; ?></p>` only highlighted the first island and discarded any trailing HTML state; attributes containing `>` or `/>` (`<script title="a>b">`, `<script data-x="a/>b">`) broke tag boundaries or falsely triggered self-closing; closing lines with code before the end tag (`var x = 1; </script>`, `echo $x; ?>`) painted the code as HTML; PHP strings containing `"?>"` prematurely closed the PHP region; PHP short echo tags `<?= ... ?>` weren't recognised; `<script type="application/json">` stayed JS; and heredocs inside Markdown shell/Ruby/PHP fences never closed.
  - _The fixes:_ rebuilt host scanning around a single loop (`scanHostFrom`) that picks the leftmost uncommented embed on each line, uses quote-aware tag-end scanning (`findTagEnd`), respects PHP strings/comments/heredocs before closing on `?>` (`findEmbedClose`), highlights code before a closing tag on mixed closing lines, adds `<?=` and `<script type="application/json">` / `importmap`, and attaches a `heredocSet` to every open embedded region so heredocs inside Markdown fences work identically to standalone files.

- **HTML / XML bare `<`, `<!DOCTYPE>`, and `<![CDATA[`**
  - _The bug:_ any bare `<` in prose (`<p>if a < b</p>`) unconditionally switched `lineMarkup` into attribute mode, turning subsequent prose words (even across lines) into attribute keys until a `>` appeared. `<!DOCTYPE html>` painted `DOCTYPE` as an attribute key, and `<![CDATA[...]]>` was parsed as tags.
  - _The fix:_ `lineMarkup` now enters tag mode only when `<` is followed by a real tag name, `/tag`, `!name`, or `?name`, keeping bare `<` as an operator; `<!DOCTYPE` and `<?xml` highlight as keywords; XML namespaced tags (`<svg:path>`) stay one tag; and `<![CDATA[...]]>` highlights cleanly as a string block across one or many lines.

- **Heredoc spaces after `<<`, leading underscores, Windows CRLF, and unquoted interpolation**
  - _The bugs:_ `parseHeredoc` (the heredoc opener parser) rejected whitespace between `<<` and the delimiter word, so standard POSIX shell `cat << EOF` and `cat <<- 'EOF'` failed completely; bare delimiters starting with `_` (`<<_EOF`) were rejected; `heredocSlot.closes` (the terminator matcher) didn't strip trailing `\r` so CRLF diffs never closed heredocs; and unquoted heredoc bodies ignored `$VAR` / `#{expr}` / `${y}` interpolations.
  - _The fixes:_ allowed spaced delimiters (quoted/escaped of any case, or conventional uppercase terminators like `EOF`/`END_SQL`, while still rejecting bit-shifts like `a << b` and `1 << N`), allowed leading `_`, stripped trailing `\r` when matching terminators, and wired unquoted heredoc bodies into `appendString` so variables and interpolations highlight while single-quoted/escaped heredocs (`<<'EOF'`, `<<\EOF`, `<<<'EOT'`) stay raw.

- **String interpolation & quote edge cases (Shell, C#, Python, SQL, Fortran, YAML, PowerShell)**
  - _The bugs:_ Shell single quotes wrongly treated `\` as an escape (`'C:\path\'` broke); Shell double-quoted command substitutions with nested quotes (`"$(echo "nested")"`) closed the outer string early; a lone apostrophe inside Shell brace expansion (`"${VAR:-don't}"`) caused `scanInterpClose` (the balanced-delimiter finder) to eat past `}` looking for a closing quote; C# verbatim interpolated strings (`$@"hi {ok ? "yes" : "no"}"`) closed early on `"yes"`; C# multi-dollar raw strings (`$$"""..."""`) still parsed single `{}` instead of requiring `{{}}`; and SQL/Fortran/YAML/PowerShell doubled-quote escapes (`'it''s'`) split into two strings (while SQL `'C:\'` broke on `\` escapes).
  - _The fixes:_ made Shell single quotes strictly raw; split Shell interpolation (`interpShell`) so `scanString` steps over both `${...}` and `$(...)`; changed `scanInterpClose` to skip inner quotes only when a matching closing quote exists before the end of the line (via `findQuoteClose`); taught `scanRaw` (the raw-string terminator scanner) to step over `{...}` and `{{...}}` interpolations in C# verbatim and multi-dollar raw strings; stored the leading `$` count of `$$"""` in `State` so N-brace interpolation works across lines; and added `DoubleEscape` to `StringRule` so `''` / `""` highlight as `Escape` inside a single uninterrupted string.

- **Markdown `snake_case`, bullet lists, and multiplication**
  - _The bug:_ Markdown previously listed `*` and `_` as ordinary string quotes, which caused every `snake_case_identifier` in prose to highlight `_case_` as a string, and every `* bullet item` or `2 * 3` to paint the rest of the line as a string.
  - _The fix:_ removed `*` and `_` from Markdown's string rules and replaced them with `scanMarkdownEmph` (a bounded emphasis scanner) that only highlights `*italic*`, `**bold**`, `_italic_`, and `__bold__` when they open and close cleanly on the same line without touching identifiers, spaces after `*`, or math.

- **Go package-qualified types, shouted constants, and JS/TS ternary + object literals**
  - _The bugs:_ any capitalized field access (`m.Width`, `f.Additions`) was mis-painted as a `Type`, while fixing that initially missed variadic parameters (`...diff.Line`), type aliases (`type A = diff.File`), return tuples (`(diff.File, error)`), type assertions (`x.(diff.File)`), generic args (`Set[diff.File]`), and directional channels (`chan<- diff.File`); all-underscore names (`__`, `_1`) and non-ASCII lowercase names (`über`, `привет`) were mis-classified as shouted `Constant`s; and in JS/TS, ternaries containing object literals (`ok ? { foo: 1 } : { bar: 2 }`) suppressed `foo` as a key and closed the ternary on `foo:` instead of the outer `:`.
  - _The fixes:_ required at least one ASCII uppercase letter and zero lowercase/non-ASCII bytes for shouted constants in `classify` (the identifier classifier); expanded `isDotType` (the context checker for `pkg.Type` vs `obj.Field`) to cover all Go type positions while keeping field accesses plain; and replaced the flat ternary counter with a brace-depth stack so `:` inside `{ ... }` highlights object keys normally without ending an enclosing ternary.

- **Dead, unmatchable, and duplicated language-table keywords**
  - _The bugs:_ Clojure and Lisp listed hyphenated and suffixed keywords (`if-let`, `when-not`, `define-syntax`, `syntax-rules`, `return-from`, `set!`, `let*`) without enabling hyphen or suffix scanning, making them dead; Crystal's `as?` and R's `data.frame` could never match; PowerShell's `$true` / `$false` / `$null` were intercepted by `$var` scanning before the word table was ever checked; and several tables had duplicate or overlapping entries (`unless` twice in Perl, `doseq` twice in Clojure, `nullptr` in C++, `void` in D, `true`/`false` in F#, type keywords in Fortran/Solidity/Verilog), while `Words()` forgot to count `Bools`.
  - _The fixes:_ enabled `Hyphen` and a `LitWordSuffix` identifier-suffix flag (`!`, `?`, `*`) on Clojure, Lisp, and Crystal; removed unmatchable `data.frame`; checked the language word table inside `$var` scanning so PowerShell `$true`/`$false` highlight as bold `Boolean` and `$null` as `Constant`; deduplicated every table; and included `Bools` in `Words()`.

---

### next-level language accuracy features

- **Full escape-sequence highlighting (`escapeLen`)**: strings now highlight complete `\xHH`, `\uHHHH`, `\UHHHHHHHH`, `\u{...}`, and octal `\033` escape sequences instead of stopping after the first two bytes.
- **Multiline string interpolations**: template literals and multiline interpolated strings (JS/TS `` `${\n ... \n}` ``, Python `f"""{\n ... \n}"""`, C# `$"""..."""` / `$$"""..."""`, Swift `"""\(...\n...)"""`, Nix `''${...}''`, Kotlin, Dart, Elixir) now keep full code highlighting across line breaks and cleanly resume the surrounding string when the closing brace or paren arrives.
- **First-class Rust highlighting**: added Rust macros (`println!`, `vec!`), character literals (`'x'`, `'\n'`), lifetimes (`'a`, `'static`, `'_`), attributes (`#[derive(...)]`, `#![allow(...)]`), and byte/C-string literals (`b"..."`, `b'x'`, `c"..."`, `cr#"..."#`).
- **First-class CSS highlighting**: stopped painting pseudo-class selectors (`a:hover`, `div:first-child`) as property keys via `keyFollowsCSS` (a CSS-aware colon check), and added `@at-rule` keywords (`@media`, `@keyframes`, `@layer`), `#RGB`/`#RRGGBB`/`#RRGGBBAA` hex colours, `--custom-properties`, and CSS numeric units (`12px`, `1.5rem`, `100vh`, `50%`, `120ms`, `2fr`).
- **Dedicated Svelte, Dockerfile, Makefile, and CMake tables**: split Svelte from Vue so `.svelte` files get single-brace `{count + 1}`, `disabled={loading}`, `{id}` shorthand, and `{#if}`/`{:else}`/`{/if}`/`{@html}` blocks without mis-highlighting literal `{braces}` in `.vue` prose; split `Dockerfile` / `Containerfile` (`Dockerfile.*`), `Makefile`, and `CMakeLists.txt` / `.cmake` out of `shellLang` into their own accurate tables.
- **Dotted decorators, generic function calls/declarations, C++14 digit separators, numeric suffixes, and more**: supported chained decorators (`@pytest.mark.parametrize`) and enabled decorators across Python, TypeScript, Java, Kotlin, Swift, Dart, Scala, Groovy, and Elixir; taught `classify` (the identifier classifier) to recognise generic functions and calls (`fn f<'a>()`, `function f<T>()`, `Map[T any]()`) as `Function`; added C++14/CUDA single-quote digit separators (`1'000'000`, `0xDEAD'BEEF`); added standard numeric suffixes (`100u64`, `3.14f32`, `10n`, `42ULL`, `1i`, `2j`) and strict `0b`/`0o` scanning; added Python `r`/`f`/`b`/`u`/`rf`/`rb` strings, D `/+ +/` nested comments, Lua levelled `--[==[...]==]` comments, YAML `|` / `>` block scalars, LaTeX `\commands`, Objective-C `@directives` and `@"..."` strings; expanded `shebang` recognition to 16+ interpreter families; and synced Markdown fence aliases across the scanner and docs builder.

---

### diff viewer, CLI, and WASM integration fixes

- **Fixed silent search-match corruption during mouse selection**
  - _The bug:_ `spansFor` (the helper in `diffview` that returns a single line's search matches) returned a sub-slice sharing the backing array of `m.matches`. When the user dragged a mouse text selection while a search was active, appending the temporary selection span onto `spans` overwrote the next search match in `m.matches` in place.
  - _The fix:_ changed `spansFor` to return a three-index slice (`m.matches[i:j:j]`), capping its capacity so appending a selection always allocates its own tiny slice instead of mutating `m.matches`.

- **Fixed split-view context lines ignoring per-side tokens**
  - _The bug:_ `Builder.Context` already stores separate `Old` and `New` tokens whenever a multiline comment or string diverges between the old and new versions of a file, but `diffview`'s `tokens` lookup always read `idx.Old(l.Old)`, even when painting the right (new-file) column in split view.
  - _The fix:_ passed the active column side into `tokens` so split view renders the left column from `Old` tokens and the right column from `New` tokens.

- **Fixed wrapped-note & headerless-commit search alignment and regex reindexing**
  - _The bugs:_ `appendRows` (the helper that maps diff lines to flat search indices) assumed `len(m.notes) + 1` pre-rows, ignoring wrapped note lines (`len(m.noteRows)`) and commits without a file header, shifting search highlights off by one or more rows. Separately, `indexAll` (which refreshes search matches when a streaming diff grows via `ExtendFile`) forgot active regex searches (`m.rx`) and fell back to literal substring matching, and `ClearSearch` didn't clear `m.rx`.
  - _The fixes:_ computed `base` from `len(m.noteRows)` plus the actual file-header presence, taught `indexAll` to rerun `scanRegex` when `m.rx` is active, and cleared `m.rx` in `ClearSearch`.

- **Wired up shebang detection in the TUI, WASM workbench, and CLI**
  - _The bug:_ `diffview`'s `buildIndex` and the WASM workbench's `HighlightCode` both passed an empty first line (`""`) into `syntax.Detect`, leaving extensionless scripts like `#!/usr/bin/env python3` completely unhighlighted even though the detector already supported shebangs.
  - _The fix:_ lazily read line 1 whenever path/extension detection returns nothing (`detectSourceLang` / `firstSourceLine` in `diffview`, line 1 in `HighlightCode`, and hunk-1 inspection in `output.Patch`).

- **Fixed the huge-commit cliff, added windowed highlighting for 50k+ files, and raised the line cap**
  - _The bugs:_ `indexFor` checked the total line count of the entire aggregate commit (`src.file.NLines() > 50,000`) instead of the individual file segment's length, so one huge lockfile disabled highlighting for every small code file in the same commit; single files over 50,000 lines got zero highlighting; and `syntaxMaxLine = 400` cut off normal long HTML/SQL/JSX lines.
  - _The fixes:_ checked segment length (`src.to - src.from`) in `indexFor`; added `windowIndexFor` / `buildWindowIndex` to highlight huge single paged files in bounded 512-line chunks (warmed with a 128-line lookback) on demand; and raised `syntaxMaxLine` to 2,048 bytes.

- **Slashed diff-painting allocations and fixed O(T²) token lookups**
  - _The bottleneck:_ `styledTextSide` (the function that paints one diff row) searched a line's tokens from index 0 on every style boundary (quadratic per line) and invoked `lipgloss.Style.Render` on every individual token fragment; `View` and `hbar` re-rendered scrollbar glyphs on every row/column; and the WASM showcase rebuilt `styles.New()` on every `HighlightCode` call.
  - _The fix:_ precomputed exact ANSI SGR open/close sequences in `styles.Styles` (`WriteSyntax` / `WriteHighlight`, falling back to `lipgloss` only when a fragment contains tabs), replaced the repeated token search with a single forward cursor, hoisted scrollbar strings out of the render loops (rendering the horizontal scrollbar in 3 runs instead of `width` calls), and cached the WASM theme once via `sync.Once`.

- **Added syntax highlighting to CLI `--color always --patch` output**
  - _What was missing:_ `output.Patch` (the non-TTY CLI patch formatter) previously wrapped lines in flat green, red, and cyan ANSI codes without using `internal/syntax`.
  - _What was added:_ `paintFile` now detects each file's language (including shebangs), scans hunks with `syntax.Builder` (resetting cleanly across hunk gaps), and paints tokens with CharmTone truecolor ANSI foregrounds while keeping diff signs (`+`/`-`), header dimming, cyan `@@` bands, and `StripANSI` round-tripping intact.
