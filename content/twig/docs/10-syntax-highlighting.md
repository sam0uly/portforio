---
title: syntax highlighting
slug: syntax-highlighting
section: under the hood
order: 10
sha: 6b1e5a8
accent: teal
lead: A 64-bit-state incremental line scanner across 69 languages, painted in CharmTone with zero hot-path allocations.
description: How twig tokenises diff lines, maps 14 token classes to CharmTone, handles embedded languages and interpolations, lists all 69 language tables, and documents every engine upgrade and fix.
art: twig-prune-right
---

Highlighting runs from a built-in scanner inside twig's single binary: no external tools, no grammar files on disk, and no regex engine. Set `"syntax": false` in [`twig.json`](./09-configuration.md) to revert to the plain diff wash, try it in [the live wasm workbench](landing://#demo), or pipe coloured diffs from the shell with `twig --color always --patch | less -R`.

---

## tokens, not a parse tree

A diff only needs keywords told from identifiers, literals from punctuation, comments from code, and keys from values. Before writing a custom scanner, two existing engines were measured:

| Engine | Footprint | Mid-file resume | Native Go / cgo |
| --- | --- | --- | --- |
| **twig scanner** | **~256 KB** | Yes (64-bit state word) | Pure Go, zero cgo |
| Chroma | 2.18 MB | No (cannot resume mid-file) | Pure Go |
| tree-sitter | 6.7 MB | Incremental parse tree | Requires cgo |

Twig follows the incremental line-state model of Reps, Teitelbaum, and Demers (TOPLAS 1983), the same principle behind VS Code's Monarch tokeniser and `micro`'s highlighter:

- **One 64-bit `State` word** carries everything a line boundary needs at zero extra per-row RAM (it only lives while scanning a file, never stored per line): open string rule, triple-quote flag, raw-string delimiter/hash/quote count, multi-dollar interpolation level, multiline string interpolation nesting depth, doc-comment flag, primary and secondary block-comment nesting depth (up to 7), YAML indented block-scalar level, markup tag and CDATA state, preprocessor line continuation, open-heredoc flag, and a 4-mode JSX state machine with a 2-frame return stack for JSX nested inside `{expressions}`.
- **Zero hot-path allocations**: language tables are plain read-only strings prepared lazily on first use (behind an inlined `atomic.Bool` fast path), indexed by a 256-byte per-language `dispatch` table, a 256-byte `identContTable`, a per-first-byte `wordLenMask` length filter, flat open-addressed keyword slices (`wordTab`), and AVX2-accelerated `strings.Index` / `strings.IndexByte` fast paths for comments and plain strings. Scanning a line allocates zero bytes, and painting in the diff viewer uses an 8-byte pointer-backed `Styles` handle, precomputed ANSI wrappers (with inline tab expansion and background padding), and stack-allocated boundary buffers.
- **32-bit packed tokens & base-anchored windows**: each token in `syntax.Index` packs into one `uint32` (**14 bits** start offset, **14 bits** length, **4 bits** token class — supporting offsets and lengths up to **16,383 bytes**), indexed by `(side, lineNumber)` relative to each side's first indexed line so a 512-line window past line 1,000,000 costs only a few kilobytes of RAM.

---

## token classes & charmtone palette

Every language maps onto 14 non-`Plain` token classes (`Plain` inherits the diff row's default wash). Colours come from Charm's CharmTone palette (`charm.land/tone`), checked for contrast across all three diff surfaces:

| Token class | Role | CharmTone colour | Hex |
| --- | --- | --- | --- |
| `Keyword` | Control flow, declarations, directives, CSS `@at-rules`, LaTeX `\commands` | Guppy | `#7272FF` |
| `Key` | Object keys, mapping keys, CSS properties, markup attributes | Guppy | `#7272FF` |
| `Type` | Types, classes, interfaces, package-qualified types | Salt | `#F7F6FB` |
| `Function` | Function definitions, calls, and Rust macros (`println!`) | Sardine | `#4FBEFE` |
| `Boolean` | `true` / `false` (and PowerShell `$true` / `$false`) literals | Sardine *(bold)* | `#4FBEFE` |
| `String` | Quoted, multi-line, raw, byte/C-string, and YAML block-scalar literals | Yam | `#FFB587` |
| `Number` | Numeric literals, type suffixes (`100u64`), C++ digit separators (`1'000`), CSS units (`12px`) | Bok | `#68FFD6` |
| `Constant` | `nil` / `null`, atoms (`:ok`), `$vars`, CSS `#hex` / `--vars`, shouted constants | Bok | `#68FFD6` |
| `Escape` | Full escape sequences (`\n`, `\xHH`, `\uHHHH`, `\UHHHHHHHH`, `\u{...}`, `\033`, `''`) and format specs (`:.2f`) | Bok | `#68FFD6` |
| `Tag` | HTML, XML, and JSX element names, decorators (`@pytest.mark.skip`), Rust lifetimes (`'a`) and `#[attr]` markers | Orchid | `#AD6EFF` |
| `Comment` | Ordinary line and block comments (including D `/+ +/` and Lua `--[==[`) | Oyster | `#858392` |
| `Doc` | Doc comments (`///`, `//!`, `/** ... */`, `{-| ... -}`) | Oyster | `#858392` |
| `Operator` | Operators | Salmon | `#FF7F90` |
| `Punct` | Brackets, braces, separators, and interpolation delimiters (`${`, `#{`, `\(`) | Zest | `#E8FE96` |

Diff backgrounds sit under token foregrounds without clobbering them:

- **Context rows**: `Pepper`.
- **Additions**: `Spinach` line wash; bold tokens on `Gator` for changed-word highlights.
- **Deletions**: `Toast` line wash; bold tokens on `Steak` for changed-word highlights.

---

## embedded languages & tricky syntax

`Builder` — the stateful file-level tokeniser that walks a diff line by line — keeps per-side embedded region state alongside the 64-bit line state so multi-language files stay readable across hunk lines:

- **`<script>` and `<style>` blocks**: in HTML, Vue, and Svelte files, `<script>` switches to JavaScript by default, TypeScript when `lang="ts"` / `"tsx"` / `"mts"` / `"cts"` or `type="text/typescript"` is set, and JSON when `type="application/json"` / `"application/ld+json"` / `"importmap"` is set; `<style>` switches to CSS (including `scss`, `sass`, `less`, `styl`). Single-line embeds (`<style>.a { color: red }</style>`), multi-line `<script\n setup\n lang="ts"\n>` opening tags, multi-line self-closing tags, multiple embeds on one line, and closing lines with code before `</script>` all highlight cleanly, while commented-out tags (`<!-- <script> -->`), lookalike tags (`</scripting>`), partial attribute names (`data-type`), and quoted `>` / `/>` inside attributes never falsely trigger or close a region.
- **Template expressions**: HTML and Vue scan `{{ ... }}` mustaches as JavaScript (skipping nested `{ ... }` objects and quoted strings); Vue also scans `:attr`, `@attr`, `#attr`, and `v-*` directive attribute values as JavaScript; Svelte has its own dedicated table scanning single-brace `{count + 1}` text expressions, `disabled={loading}` / `{id}` attribute expressions, and `{#if}` / `{:else}` / `{/if}` / `{@html}` control blocks; and Elixir EEx / Phoenix HEEx templates (`.eex`, `.heex`) have their own HTML-with-Elixir table for `<%= ... %>`, `<% ... %>`, and `<%# ... %>` comments.
- **PHP islands**: `.php` files start in HTML (`phpPageLang`) and switch to the PHP scanner inside both `<?php ... ?>` and short-echo `<?= ... ?>` tags — single-line, multi-island, multi-line, or directly inside open HTML attribute strings (`<a href="<?= $a ?>/<?= $b ?>">`) — while ignoring `?>` inside PHP quoted strings, block comments, and heredocs.
- **Markdown code fences & safe emphasis**: triple (or 4+ backtick / tilde) fences switch to the language matching the info tag (with full heredoc tracking inside fenced shell/Ruby/PHP blocks) and return to Markdown at the matching closer, while CommonMark inline code spans (`` `code` ``, ```` ```inline``` ````) never open false fences. Inline `***bold italic***`, `**bold**`, `*italic*`, `___bold italic___`, `__bold__`, and `_italic_` skip inline backtick spans and only highlight when properly bounded, so `snake_case_names`, bullet lists (`* item`), and multiplication (`2 * 3` / `a*b*c`) stay clean.
- **String interpolations (single-line & multi-line) & format specifiers**: JS/TS template literals (`` `${expr}` ``), Python f-strings (`f"{x:.2f}"` with `{{`/`}}` escapes), C# interpolated / verbatim / multi-dollar raw strings (`$"{x}"`, `$@"..."`, `$$"""{{x}}"""`), Ruby/Crystal/Elixir (`#{expr}`), Swift (`\(expr)`), Shell/Dockerfile/PowerShell (`${VAR}`, `${#arr[@]}`, `${path##*/}`, `$(cmd)`, `$var`), PHP (`$var`, `{$obj->prop}`), Perl/Kotlin/Dart/Groovy (`$var`, `${expr}`), and Nix (`''${expr}''`) highlight real code inside interpolations — even across line breaks — while `printf` format verbs (`%+v`, `%02d`, `%.2f`, `%w`, `%(name)s`, `%%`) and Rust `format!` placeholders (`{}`, `{name:?}`, `{0:08x}`, `{{`/`}}`) highlight as `Escape` inside strings without false-matching prose (`50% done`) or JSON literals (`"{ \"a\": 1 }"`).
- **Heredoc FIFO queues**: shell, Dockerfile, Ruby, PHP, Perl, and HCL push per-file terminators onto a per-side FIFO queue (up to **8 slots**), supporting spaces after `<<` (`cat << EOF`, `cat <<- 'EOF'`), file-descriptor prefixes (`0<<EOF`), arithmetic parens before a heredoc (`if (( n > 0 )); then cat << EOF`), hyphenated words (`<<END-OF-FILE`), Ruby/Perl backtick heredocs (`` <<`CMD` ``), PHP 7.3+ lowercase delimiters and trailing expressions on closing lines (`EOT . "!"; ?>`), leading underscores (`<<_EOF`), Windows CRLF endings, multiple heredocs on one line, and live interpolation inside unquoted heredoc bodies while keeping single-quoted/escaped heredocs raw and honouring HCL's `$${` escape.
- **Raw strings & special literals**: Rust `r"..."`/`r#"..."#`/`br#"..."#`/`cr#"..."#`/`b"..."`/`c"..."`/`b'x'`/`r#ident`, Python `r`/`f`/`b`/`u`/`rf`/`rb` strings, Swift `#"..."#` and multi-line `#"""..."""#`, C# `@"..."` and 3+-quote `""""...""""`, Lua `[==[...]==]`, C++ `R"delim(...)delim"` (plus `LR"`, `uR"`, `UR"`, `u8R"`) and `1'000'000` digit separators, PostgreSQL `$$...$$` / `$tag$...$tag$` dollar-quoted strings, Nim `r"..."`/`r"""..."""`, Kotlin raw triple strings `"""..."""`, SQL/Fortran/YAML/PowerShell doubled-quote escapes (`'it''s'`), Shell ANSI-C `$'...'` strings, YAML `|` / `>` indented block scalars (`---`, `...`, `&anchor`, `*alias`, `!!tag`), HTML/XML character entities (`&amp;`, `&#x20;`), and XML `<![CDATA[...]]>`.
- **Nested & secondary block comments**: nesting languages (Rust, Kotlin, Swift, Scala, Dart, Haskell, Elm, OCaml, Julia, D, Nim, Common Lisp `#| ... |#`, F#, PureScript) track depth up to **7**, D also nests secondary `/+ ... +/` comments, Lua tracks levelled `--[==[ ... ]==]` block comments, and Ruby (`=begin`…`=end`) and Perl POD (`=pod`/`=head1`…`=cut`/`=end`) track line-start documentation blocks.
- **JSX & regex disambiguation**: JS/JSX and TSX run a 4-mode state machine (`modeJS`, `modeTag`, `modeChildren`, `modeExpr`) with 4-bit nesting depth (up to 15), a 2-frame return stack for JSX nested inside `{expressions}` and prop values, `//` and `/* ... */` comments inside tags, multiline string attributes, TypeScript generic JSX tags (`<List<() => void> />`), and line-comment preservation of the "expression may start here" flag so `return <div />` and `const re = // note\n /foo/g` both highlight accurately.

---

## practical limits & honest non-goals

A fast line scanner trades away full type-checked AST context on purpose and caps pathological inputs so highlighting never stalls a scroll frame:

- **Length & size caps**: lines over **2,048 bytes** stay plain (skipping minified bundles while covering long HTML, SQL, JSX, and struct-tag lines well inside the 16,383-byte packed token cap). Single files over **50,000 rows** — both paged and resident parsed diffs — switch automatically to **windowed highlighting** (base-anchored 512-line chunks warmed by a 128-line lookback, costing only a few kilobytes even past line 1,000,000) instead of dropping colour, and aggregate commits check each file segment's own size so one giant lockfile never disables syntax highlighting for the small code files beside it. The syntax cache holds at most **16 entries**, **8 MiB per entry**, and **32 MiB total** (see [architecture & speed](./11-architecture.md)).
- **Shebang detection everywhere**: the TUI diff viewer, the CLI `--color always --patch` renderer, the docs compiler, and the browser WASM workbench all fall back to line-1 shebang detection (`python`, `node`/`nodejs`/`deno`/`bun`, `ts-node`/`tsx`, `ruby`, `lua`/`luajit`, `perl`, `php`, `awk`/`gawk`/`mawk`, `pwsh`, `elixir`, `julia`, `Rscript`, `crystal`, `raku`, `tclsh`/`wish`, and `sh`/`bash`/`zsh`/`dash`/`fish`/`ksh`/`ash`/`mksh` — including versioned names like `ruby3.2`, `lua5.4`, `perl5`, and `node20`) for extensionless scripts.
- **Hunk gaps**: paged diffs fast-forward scanner state across skipped source lines between hunks (up to 4,096 lines) so mid-comment and mid-string hunks stay accurate; small resident diffs without full-file context reset scanner state across hunk boundaries so an unclosed block in an earlier hunk never bleeds into a later hunk.

> [!FYI] constructs a scanner still deliberately leaves plain
> Where an edge case needs a full grammar parser or type checker, twig degrades cleanly to plain text rather than guessing wrong:
>
> - Crystal `%w(...)` / Ruby `%q[...]` arbitrary-delimiter percent literals
> - Semantic symbol classification that requires cross-file type resolution (such as telling a lowercase type alias from a variable without a declaration keyword)

---

## all 69 language tables

`internal/syntax/langs.go` ships **69 language tables** (including separate tables for pure PHP code/fences vs `.php` HTML pages, Elixir vs `.eex`/`.heex` templates, Vue vs Svelte components, and dedicated Dockerfile, Makefile, and CMake tables). Anything outside this list keeps the plain diff wash.

<details>
<summary>complete 69-language reference (extensions, exact filenames, and markdown fence tags)</summary>

| # | Language | Extensions | Exact filenames | Markdown fence tags |
| ---: | --- | --- | --- | --- |
| 1 | `go` | `.go` | - | `go`, `golang` |
| 2 | `rust` | `.rs` | - | `rust`, `rs` |
| 3 | `python` | `.py`, `.pyi`, `.pyw`, `.bzl`, `.bazel`, `.star` | `BUILD`, `BUILD.bazel`, `WORKSPACE`, `WORKSPACE.bazel`, `SConstruct`, `SConscript` | `python`, `py` |
| 4 | `javascript` | `.js`, `.jsx`, `.mjs`, `.cjs` | - | `js`, `javascript`, `jsx`, `mjs`, `cjs` |
| 5 | `typescript` | `.ts`, `.mts`, `.cts` | - | `ts`, `typescript`, `mts`, `cts` |
| 6 | `tsx` | `.tsx` | - | `tsx` |
| 7 | `c` | `.c`, `.h` | - | `c`, `h` |
| 8 | `cpp` | `.cc`, `.cpp`, `.cxx`, `.hpp`, `.hh`, `.hxx`, `.ino` | - | `cpp`, `c++`, `cc`, `cxx`, `hpp` |
| 9 | `java` | `.java` | - | `java` |
| 10 | `csharp` | `.cs` | - | `cs`, `csharp`, `c#` |
| 11 | `ruby` | `.rb`, `.rake`, `.gemspec` | `Gemfile`, `Rakefile`, `Vagrantfile`, `Podfile`, `Fastfile`, `Brewfile` | `ruby`, `rb`, `rake` |
| 12 | `php` *(code)* | *(embedded in `<?php ... ?>` / `<?= ... ?>`)* | - | `php` |
| 13 | `php` *(page)* | `.php` | - | - |
| 14 | `shell` | `.sh`, `.bash`, `.zsh`, `.fish`, `.ksh` | `.gitignore`, `.gitattributes`, `.dockerignore`, `.env`, `.env.*`, `.bashrc`, `.bash_profile`, `.zshrc`, `.zprofile`, `.profile` | `sh`, `bash`, `shell`, `zsh`, `fish`, `ksh`, `console`, `dotenv`, `env`, `gitignore` |
| 15 | `dockerfile` | `.dockerfile` | `Dockerfile`, `Containerfile`, `Dockerfile.*`, `Containerfile.*` | `dockerfile`, `docker` |
| 16 | `makefile` | `.mk`, `.mak` | `Makefile`, `makefile`, `GNUmakefile`, `Makefile.*`, `Justfile`, `justfile` | `makefile`, `make`, `mk` |
| 17 | `cmake` | `.cmake` | `CMakeLists.txt` | `cmake` |
| 18 | `lua` | `.lua` | - | `lua` |
| 19 | `sql` | `.sql` | - | `sql` |
| 20 | `json` | `.json`, `.jsonc`, `.jsonl`, `.ndjson`, `.webmanifest` | `.eslintrc`, `.prettierrc`, `.babelrc`, `.swcrc` | `json`, `jsonc`, `jsonl`, `ndjson` |
| 21 | `yaml` | `.yml`, `.yaml` | - | `yaml`, `yml` |
| 22 | `toml` | `.toml` | `Cargo.lock` | `toml` |
| 23 | `html` | `.html`, `.htm`, `.xhtml` | - | `html`, `htm` |
| 24 | `vue` | `.vue` | - | `vue` |
| 25 | `svelte` | `.svelte` | - | `svelte` |
| 26 | `css` | `.css`, `.scss`, `.sass`, `.less` | - | `css`, `scss`, `sass`, `less` |
| 27 | `xml` | `.xml`, `.plist`, `.svg`, `.xsd`, `.xsl`, `.rss` | - | `xml`, `svg` |
| 28 | `markdown` | `.md`, `.markdown`, `.mdown` | - | `markdown`, `md` |
| 29 | `kotlin` | `.kt`, `.kts` | - | `kotlin`, `kt` |
| 30 | `swift` | `.swift` | - | `swift` |
| 31 | `scala` | `.scala`, `.sc` | - | `scala` |
| 32 | `dart` | `.dart` | - | `dart` |
| 33 | `groovy` | `.groovy`, `.gradle`, `.gvy` | `Jenkinsfile` | `groovy`, `gradle` |
| 34 | `elixir` | `.ex`, `.exs` | - | `elixir`, `ex`, `exs` |
| 35 | `heex` *(EEx/HEEx)* | `.eex`, `.heex` | - | `eex`, `heex` |
| 36 | `erlang` | `.erl`, `.hrl` | - | `erlang`, `erl` |
| 37 | `haskell` | `.hs`, `.lhs` | - | `haskell`, `hs` |
| 38 | `elm` | `.elm` | - | `elm` |
| 39 | `ocaml` | `.ml`, `.mli` | - | `ocaml`, `ml` |
| 40 | `clojure` | `.clj`, `.cljs`, `.cljc`, `.edn` | - | `clojure`, `clj` |
| 41 | `zig` | `.zig` | - | `zig` |
| 42 | `r` | `.r` | - | `r` |
| 43 | `julia` | `.jl` | - | `julia`, `jl` |
| 44 | `perl` | `.pl`, `.pm`, `.t` | - | `perl`, `pl` |
| 45 | `powershell` | `.ps1`, `.psm1`, `.psd1` | - | `powershell`, `ps1`, `pwsh` |
| 46 | `asm` | `.s`, `.asm`, `.nasm` | - | `asm`, `nasm` |
| 47 | `solidity` | `.sol` | - | `solidity`, `sol` |
| 48 | `proto` | `.proto` | - | `proto`, `protobuf` |
| 49 | `graphql` | `.graphql`, `.gql` | - | `graphql`, `gql` |
| 50 | `hcl` | `.tf`, `.tfvars`, `.hcl`, `.nomad` | - | `hcl`, `terraform`, `tf` |
| 51 | `nix` | `.nix` | - | `nix` |
| 52 | `ini` | `.ini`, `.cfg`, `.conf`, `.properties` | - | `ini`, `conf`, `cfg`, `properties`, `gitconfig` |
| 53 | `d` | `.d`, `.di` | - | `d`, `di` |
| 54 | `nim` | `.nim`, `.nims`, `.nimble` | - | `nim` |
| 55 | `crystal` | `.cr` | - | `crystal`, `cr` |
| 56 | `objc` | `.m`, `.mm` | - | `objc`, `objective-c` |
| 57 | `cuda` | `.cu`, `.cuh` | - | `cuda`, `cu`, `cuh` |
| 58 | `fortran` | `.f`, `.f90`, `.f95`, `.f03`, `.f08`, `.for` | - | `fortran`, `f90`, `f95` |
| 59 | `latex` | `.tex`, `.sty`, `.cls` | - | `latex`, `tex` |
| 60 | `verilog` | `.v`, `.sv`, `.svh`, `.vh` | - | `verilog`, `systemverilog`, `sv`, `svh` |
| 61 | `awk` | `.awk` | - | `awk` |
| 62 | `tcl` | `.tcl`, `.tk`, `.exp`, `.itcl` | - | `tcl` |
| 63 | `batch` | `.bat`, `.cmd` | - | `batch`, `bat`, `cmd` |
| 64 | `vim` | `.vim` | - | `vim`, `vimscript` |
| 65 | `lisp` | `.scm`, `.lisp`, `.el` | - | `lisp`, `scheme`, `scm`, `cl`, `el`, `elisp` |
| 66 | `fsharp` | `.fs`, `.fsi`, `.fsx` | - | `fsharp`, `f#`, `fs` |
| 67 | `purescript` | `.purs` | - | `purescript`, `purs` |
| 68 | `raku` | `.raku`, `.rakumod`, `.p6`, `.pl6`, `.pm6` | - | `raku` |
| 69 | `nginx` | - | `nginx.conf` | `nginx` |

</details>

To add a language not listed here, see [adding a syntax language table](./12-development.md).

---

## changelog

Below is a plain-English record of the major syntax-highlighting overhaul — every bug that was found, every new capability added, and how each fix works.

### core scanner & state architecture

- **Upgraded `State` (the per-line carry-over word) from 32 bits to 64 bits**
  - *Why it was needed:* the old 32-bit state had completely run out of bits, which forced JSX nesting to cap out at 3 levels, dropped JSX context when a multiline comment or template string opened inside `{expr}`, and left no room for YAML block scalars, secondary comments, or multiline string interpolations.
  - *How it was built:* widened `State` to a 64-bit integer. Because `State` only lives on the stack while scanning a file and is never stored per row, memory usage stayed identical while unlocking 15 levels of JSX nesting, a 2-frame return stack for JSX inside `{expressions}`, secondary block comments, YAML block-scalar indentation tracking, and multiline interpolation tracking.

- **Fixed hunk-gap bleeding and mid-file state loss**
  - *The bug:* when a diff jumped between two hunks (skipping untouched lines in between), an unclosed `/*` comment or raw string in hunk 1 bled straight into hunk 2 and painted real code as a comment. Meanwhile, in large paged diffs that *do* have the underlying file available, jumping into the middle of an existing block comment painted it as plain code.
  - *The fix:* added `Builder.Reset` (which clears both sides' open state) and `Builder.SkipOld` / `Builder.SkipNew` / `Builder.SkipContext` (which advance scanner state through skipped lines without storing tokens). In `diffview`'s `buildIndex` (the function that builds a file's token index), paged diffs now fast-forward up to 4,096 skipped source lines via `File.SourceLine` (which reads any line of the old or new file on demand) to keep exact mid-file state, while small resident diffs reset cleanly across hunk headers so nothing bleeds across gaps.

- **Fixed `Builder.Context` and `Builder.SkipContext` silently sharing mismatched embed state**
  - *The bug:* `Builder.Context` (the method that tokenises an unchanged diff line shared by both sides of a file) checks whether the old side and new side are in the same state so it can scan the line once instead of twice. Previously it compared the embedded-region state *after* scanning the old side had already modified it. If the old side started inside `<script>` and closed it on that line, its post-scan state became empty — accidentally matching the new side's empty state and skipping the new side's scan, copying JS tokens onto an HTML line.
  - *The fix:* snapshot both sides' embedded-region and heredoc state *before* scanning the old side, and only share tokens when the pre-scan states truly match.

- **Removed unreachable dead code from the hot loops**
  - *The issue:* `lineJS` (the main code scanner) still carried an unreachable HTML tag branch even though all markup languages route to `lineMarkup` (the dedicated HTML/XML/Vue/Svelte scanner), and `lineMarkup` carried a dozen unused local variables for features no markup language uses.
  - *The fix:* stripped the unreachable markup code out of `lineJS` and trimmed `lineMarkup` down to only the locals markup languages actually need.

---

### bug fixes across languages & constructs

- **JSX nesting, JSX inside `{expressions}`, tag comments, multiline attributes, and arrow generics**
  - *The bugs:* closing an inner JSX tag (`<span>hi</span>` inside `<div>`) miscalculated depth and broke outer text mode; opening JSX inside `{items.map(x => <li />)}` or prop values (`footer={<Button />}`) couldn't return to the enclosing expression; `return <div />` failed because `return` wasn't recognised as allowing an expression after it; `//` and `/* ... */` comments inside JSX tags highlighted comment words as attribute keys; multiline quoted JSX attributes lost their string state; and TypeScript generic components with arrow functions (`<List<() => void> />`) closed the generic list early on the `>` inside `=>`.
  - *The fixes:* fixed element depth counting in `openTag` (the helper that parses a JSX `<Tag>` opener), added a 2-frame return stack popped by `popElement` (the helper that closes an element and restores its parent mode), taught `exprOKAt` / `exprOKAfter` (the expression-position checks) about keywords like `return`/`yield`/`await`/`throw`/`case`, added full line/block comment and multiline string handling to `lineTag` (the JSX attribute scanner), preserved JSX state across multiline comments/strings inside `{expr}`, and taught `matchJSXGeneric` (the generic type-argument matcher) to skip quoted strings and `=>` arrows.

- **Line comments wiping next-line regex and JSX detection**
  - *The bug:* writing `const re = // note` followed by `/foo/g` on the next line (or putting a comment-only line between `=` and `/foo/g`) cleared the "expression can start here" flag, making `/foo/g` look like division instead of a regex literal. Similarly, `}` was accepted before a regex on the same line but not across a line break (`if (x) {}\n/re/g`).
  - *The fix:* line comments now preserve the expression flag across comment-only lines, compute it from the code before a trailing comment (`src[:i]`), and `exprOKAfter` now treats `}` consistently with `exprOKAt`.

- **Embedded regions (`<script>`, `<style>`, `<?php`, `<?=`, Markdown fences)**
  - *The bugs:* commented-out tags like `<!-- <script> -->` still opened a JS embed; single-line embeds like `<p><?php echo $a; ?> <?php echo $b; ?></p>` only highlighted the first island and discarded any trailing HTML state; attributes containing `>` or `/>` (`<script title="a>b">`, `<script data-x="a/>b">`) broke tag boundaries or falsely triggered self-closing; closing lines with code before the end tag (`var x = 1; </script>`, `echo $x; ?>`) painted the code as HTML; PHP strings containing `"?>"` prematurely closed the PHP region; PHP short echo tags `<?= ... ?>` weren't recognised; `<script type="application/json">` stayed JS; and heredocs inside Markdown shell/Ruby/PHP fences never closed.
  - *The fixes:* rebuilt host scanning around a single loop (`scanHostFrom`) that picks the leftmost uncommented embed on each line, uses quote-aware tag-end scanning (`findTagEnd`), respects PHP strings/comments/heredocs before closing on `?>` (`findEmbedClose`), highlights code before a closing tag on mixed closing lines, adds `<?=` and `<script type="application/json">` / `importmap`, and attaches a `heredocSet` to every open embedded region so heredocs inside Markdown fences work identically to standalone files.

- **HTML / XML bare `<`, `<!DOCTYPE>`, and `<![CDATA[`**
  - *The bug:* any bare `<` in prose (`<p>if a < b</p>`) unconditionally switched `lineMarkup` into attribute mode, turning subsequent prose words (even across lines) into attribute keys until a `>` appeared. `<!DOCTYPE html>` painted `DOCTYPE` as an attribute key, and `<![CDATA[...]]>` was parsed as tags.
  - *The fix:* `lineMarkup` now enters tag mode only when `<` is followed by a real tag name, `/tag`, `!name`, or `?name`, keeping bare `<` as an operator; `<!DOCTYPE` and `<?xml` highlight as keywords; XML namespaced tags (`<svg:path>`) stay one tag; and `<![CDATA[...]]>` highlights cleanly as a string block across one or many lines.

- **Heredoc spaces after `<<`, leading underscores, Windows CRLF, and unquoted interpolation**
  - *The bugs:* `parseHeredoc` (the heredoc opener parser) rejected whitespace between `<<` and the delimiter word, so standard POSIX shell `cat << EOF` and `cat <<- 'EOF'` failed completely; bare delimiters starting with `_` (`<<_EOF`) were rejected; `heredocSlot.closes` (the terminator matcher) didn't strip trailing `\r` so CRLF diffs never closed heredocs; and unquoted heredoc bodies ignored `$VAR` / `#{expr}` / `${y}` interpolations.
  - *The fixes:* allowed spaced delimiters (quoted/escaped of any case, or conventional uppercase terminators like `EOF`/`END_SQL`, while still rejecting bit-shifts like `a << b` and `1 << N`), allowed leading `_`, stripped trailing `\r` when matching terminators, and wired unquoted heredoc bodies into `appendString` so variables and interpolations highlight while single-quoted/escaped heredocs (`<<'EOF'`, `<<\EOF`, `<<<'EOT'`) stay raw.

- **String interpolation & quote edge cases (Shell, C#, Python, SQL, Fortran, YAML, PowerShell)**
  - *The bugs:* Shell single quotes wrongly treated `\` as an escape (`'C:\path\'` broke); Shell double-quoted command substitutions with nested quotes (`"$(echo "nested")"`) closed the outer string early; a lone apostrophe inside Shell brace expansion (`"${VAR:-don't}"`) caused `scanInterpClose` (the balanced-delimiter finder) to eat past `}` looking for a closing quote; C# verbatim interpolated strings (`$@"hi {ok ? "yes" : "no"}"`) closed early on `"yes"`; C# multi-dollar raw strings (`$$"""..."""`) still parsed single `{}` instead of requiring `{{}}`; and SQL/Fortran/YAML/PowerShell doubled-quote escapes (`'it''s'`) split into two strings (while SQL `'C:\'` broke on `\` escapes).
  - *The fixes:* made Shell single quotes strictly raw; split Shell interpolation (`interpShell`) so `scanString` steps over both `${...}` and `$(...)`; changed `scanInterpClose` to skip inner quotes only when a matching closing quote exists before the end of the line (via `findQuoteClose`); taught `scanRaw` (the raw-string terminator scanner) to step over `{...}` and `{{...}}` interpolations in C# verbatim and multi-dollar raw strings; stored the leading `$` count of `$$"""` in `State` so N-brace interpolation works across lines; and added `DoubleEscape` to `StringRule` so `''` / `""` highlight as `Escape` inside a single uninterrupted string.

- **Markdown `snake_case`, bullet lists, and multiplication**
  - *The bug:* Markdown previously listed `*` and `_` as ordinary string quotes, which caused every `snake_case_identifier` in prose to highlight `_case_` as a string, and every `* bullet item` or `2 * 3` to paint the rest of the line as a string.
  - *The fix:* removed `*` and `_` from Markdown's string rules and replaced them with `scanMarkdownEmph` (a bounded emphasis scanner) that only highlights `*italic*`, `**bold**`, `_italic_`, and `__bold__` when they open and close cleanly on the same line without touching identifiers, spaces after `*`, or math.

- **Go package-qualified types, shouted constants, and JS/TS ternary + object literals**
  - *The bugs:* any capitalized field access (`m.Width`, `f.Additions`) was mis-painted as a `Type`, while fixing that initially missed variadic parameters (`...diff.Line`), type aliases (`type A = diff.File`), return tuples (`(diff.File, error)`), type assertions (`x.(diff.File)`), generic args (`Set[diff.File]`), and directional channels (`chan<- diff.File`); all-underscore names (`__`, `_1`) and non-ASCII lowercase names (`über`, `привет`) were mis-classified as shouted `Constant`s; and in JS/TS, ternaries containing object literals (`ok ? { foo: 1 } : { bar: 2 }`) suppressed `foo` as a key and closed the ternary on `foo:` instead of the outer `:`.
  - *The fixes:* required at least one ASCII uppercase letter and zero lowercase/non-ASCII bytes for shouted constants in `classify` (the identifier classifier); expanded `isDotType` (the context checker for `pkg.Type` vs `obj.Field`) to cover all Go type positions while keeping field accesses plain; and replaced the flat ternary counter with a brace-depth stack so `:` inside `{ ... }` highlights object keys normally without ending an enclosing ternary.

- **Dead, unmatchable, and duplicated language-table keywords**
  - *The bugs:* Clojure and Lisp listed hyphenated and suffixed keywords (`if-let`, `when-not`, `define-syntax`, `syntax-rules`, `return-from`, `set!`, `let*`) without enabling hyphen or suffix scanning, making them dead; Crystal's `as?` and R's `data.frame` could never match; PowerShell's `$true` / `$false` / `$null` were intercepted by `$var` scanning before the word table was ever checked; and several tables had duplicate or overlapping entries (`unless` twice in Perl, `doseq` twice in Clojure, `nullptr` in C++, `void` in D, `true`/`false` in F#, type keywords in Fortran/Solidity/Verilog), while `Words()` forgot to count `Bools`.
  - *The fixes:* enabled `Hyphen` and a `LitWordSuffix` identifier-suffix flag (`!`, `?`, `*`) on Clojure, Lisp, and Crystal; removed unmatchable `data.frame`; checked the language word table inside `$var` scanning so PowerShell `$true`/`$false` highlight as bold `Boolean` and `$null` as `Constant`; deduplicated every table; and included `Bools` in `Words()`.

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
  - *The bug:* `spansFor` (the helper in `diffview` that returns a single line's search matches) returned a sub-slice sharing the backing array of `m.matches`. When the user dragged a mouse text selection while a search was active, appending the temporary selection span onto `spans` overwrote the next search match in `m.matches` in place.
  - *The fix:* changed `spansFor` to return a three-index slice (`m.matches[i:j:j]`), capping its capacity so appending a selection always allocates its own tiny slice instead of mutating `m.matches`.

- **Fixed split-view context lines ignoring per-side tokens**
  - *The bug:* `Builder.Context` already stores separate `Old` and `New` tokens whenever a multiline comment or string diverges between the old and new versions of a file, but `diffview`'s `tokens` lookup always read `idx.Old(l.Old)` — even when painting the right (new-file) column in split view.
  - *The fix:* passed the active column side into `tokens` so split view renders the left column from `Old` tokens and the right column from `New` tokens.

- **Fixed wrapped-note & headerless-commit search alignment and regex reindexing**
  - *The bugs:* `appendRows` (the helper that maps diff lines to flat search indices) assumed `len(m.notes) + 1` pre-rows, ignoring wrapped note lines (`len(m.noteRows)`) and commits without a file header — shifting search highlights off by one or more rows. Separately, `indexAll` (which refreshes search matches when a streaming diff grows via `ExtendFile`) forgot active regex searches (`m.rx`) and fell back to literal substring matching, and `ClearSearch` didn't clear `m.rx`.
  - *The fixes:* computed `base` from `len(m.noteRows)` plus the actual file-header presence, taught `indexAll` to rerun `scanRegex` when `m.rx` is active, and cleared `m.rx` in `ClearSearch`.

- **Wired up shebang detection in the TUI, WASM workbench, and CLI**
  - *The bug:* `diffview`'s `buildIndex` and the WASM workbench's `HighlightCode` both passed an empty first line (`""`) into `syntax.Detect`, leaving extensionless scripts like `#!/usr/bin/env python3` completely unhighlighted even though the detector already supported shebangs.
  - *The fix:* lazily read line 1 whenever path/extension detection returns nothing (`detectSourceLang` / `firstSourceLine` in `diffview`, line 1 in `HighlightCode`, and hunk-1 inspection in `output.Patch`).

- **Fixed the huge-commit cliff, added windowed highlighting for 50k+ files, and raised the line cap**
  - *The bugs:* `indexFor` checked the total line count of the entire aggregate commit (`src.file.NLines() > 50,000`) instead of the individual file segment's length, so one huge lockfile disabled highlighting for every small code file in the same commit; single files over 50,000 lines got zero highlighting; and `syntaxMaxLine = 400` cut off normal long HTML/SQL/JSX lines.
  - *The fixes:* checked segment length (`src.to - src.from`) in `indexFor`; added `windowIndexFor` / `buildWindowIndex` to highlight huge single paged files in bounded 512-line chunks (warmed with a 128-line lookback) on demand; and raised `syntaxMaxLine` to 2,048 bytes.

- **Slashed diff-painting allocations and fixed O(T²) token lookups**
  - *The bottleneck:* `styledTextSide` (the function that paints one diff row) searched a line's tokens from index 0 on every style boundary (quadratic per line) and invoked `lipgloss.Style.Render` on every individual token fragment; `View` and `hbar` re-rendered scrollbar glyphs on every row/column; and the WASM showcase rebuilt `styles.New()` on every `HighlightCode` call.
  - *The fix:* precomputed exact ANSI SGR open/close sequences in `styles.Styles` (`WriteSyntax` / `WriteHighlight`, falling back to `lipgloss` only when a fragment contains tabs), replaced the repeated token search with a single forward cursor, hoisted scrollbar strings out of the render loops (rendering the horizontal scrollbar in 3 runs instead of `width` calls), and cached the WASM theme once via `sync.Once`.

- **Added syntax highlighting to CLI `--color always --patch` output**
  - *What was missing:* `output.Patch` (the non-TTY CLI patch formatter) previously wrapped lines in flat green, red, and cyan ANSI codes without using `internal/syntax`.
  - *What was added:* `paintFile` now detects each file's language (including shebangs), scans hunks with `syntax.Builder` (resetting cleanly across hunk gaps), and paints tokens with CharmTone truecolor ANSI foregrounds while keeping diff signs (`+`/`-`), header dimming, cyan `@@` bands, and `StripANSI` round-tripping intact.

---

### deep audit round 2 — memory, rendering speed, and edge-case accuracy

- **Eliminated 17 KB per-token stack copies and slashed row-painting allocations**
  - *The bottleneck:* `styles.Styles` (the theme struct holding all pre-built Lip Gloss styles and ANSI tables) was roughly 17 KB wide and passed by value on every call to `WriteSyntax` and `WriteHighlight` (the helpers that paint individual syntax tokens), forcing `diffview`'s `styledTextSide` (the per-row painter) onto a ~35 KB stack frame. In addition, `padLine` (the helper that fills a diff line's background out to the viewport edge) re-parsed ANSI codes with `lipgloss.Width` and ran `lipgloss.Style.Render` on `strings.Repeat(" ", pad)` on every changed row, while `boundarySet` and `tokenBounds` (which merge word-diff, search, and token cut points) allocated heap slices per row.
  - *The fix:* turned `Styles` into an 8-byte pointer wrapper around an immutable `theme` struct (zero API changes for callers); expanded tabs to 4 spaces directly inside `WriteSyntax` and `WriteHighlight` instead of falling back to Lip Gloss; added `WritePad` and `PadSyntax` (zero-alloc background padding from a static 256-space constant); added a fast ASCII display-width pass so unified diff rows paint tokens and trailing padding into one pre-sized `strings.Builder`; and backed `boundarySetInto` with a stack-allocated `[64]int` scratch array.

- **Fixed windowed syntax RAM blowup past line 550k, upgraded token packing to 14-bit offsets, and moved `Index` to geometric non-copying slabs**
  - *The bugs & bottlenecks:* `side` (the per-side line table inside `syntax.Index`) previously allocated dense slices from line 1 up to the highest line number, so a 512-line syntax window scrolled past line 550,000 silently exceeded the 8 MiB index cap and dropped highlighting completely. In addition, growing a large index triggered over 100 reallocations across separate token, offset, and count slices (`Index.toks`, `side.off`, and `side.num`), copying dead backing arrays on every growth step. Separately, `packSpan` (which packs a token into one 32-bit word) checked `s.End > 4095` instead of `s.End - s.Start`, and only used 12 bits for offset and length even though twig only has 15 token classes (which fit in 4 bits).
  - *The fixes:* anchored each `side` table at its first indexed line (`base`), shrinking a 512-line window at line 1,000,000 from 8+ MiB to a few kilobytes; replaced `Index.toks` with geometric non-copying slabs (`512` words doubling up to `65,536` words / 256 KiB, backed by an inline 12-slab header array) so earlier tokens are never reallocated or copied; replaced `side.off` and `side.num` with a single `bits.Len32`-addressed geometric page table storing one packed 64-bit `(slab | offset | count)` entry per line; added lazy side divergence (`Index.diverged`) so context-only builds share one side table until the first old/new edit or line shift; added `NewBuilderCap` (a pre-sized builder constructor) and an inline `[32]Span` scratch buffer inside `Builder`; enabled windowed highlighting for large (>50k line) non-paged diffs too (not just paged ones); and re-packed tokens as **`[14-bit start | 14-bit length | 4-bit class]`**, quadrupling the maximum token offset and length from 4,095 to **16,383 bytes**.

- **256-byte lexer dispatch table, flat open-addressed word tables, fast-path plain strings, and single-pass `Detect`**
  - *The bottlenecks:* `lineJS` (the main token scanner loop) previously copied ~35 language fields on every line and checked dozens of per-language special-byte and literal-flag branches on every character; `lookupWord` hashed every identifier (including 1-letter variable names) through a Go runtime map; `buildWordSet` split word lists with `strings.Fields` and inserted three copies of every case-insensitive word (still missing mixed case like `SelectDistinct`); `appendStringState` ran the full multi-interpolation loop on ordinary escape-only strings; and `Detect` (file-to-language detection) scanned every path multiple times via `filepath.Base`, `filepath.Ext`, `strings.ToLower`, and Go maps.
  - *The fixes:* added a precomputed 256-byte per-language `dispatch` table (`prepared.dispatch`) that routes whitespace, fast identifiers, digits, punctuation, and operators directly in one byte lookup and only enters special-construct checks for bytes that language actually uses; replaced each language's keyword Go map with a flat power-of-two open-addressed slice (`wordTab`) fronted by first-byte and min/max length guards (matching case-insensitive words through a zero-alloc stack buffer); added a fast path in `appendStringState` for plain/escape-only/printf strings (using SIMD `strings.IndexByte` when no format verbs are active) and a single-pass fast path in `scanString`; added a fast path in `Builder.Context` / `SkipContext` avoiding a ~490-byte heredoc comparison when neither side has open embeds or heredocs; capped token emission past byte 16,383 on giant minified lines while still tracking open comment/string state; and rewrote `Detect` (and `shebang`) around a single backward path scan plus flat open-addressed filename and extension tables with zero heap allocations.

- **Fixed CLI patch highlighting corrupting hunks on `---` / `+++` code lines and upgraded `StripANSI`**
  - *The bugs:* in `output`'s `paintFile` and `paint` (the CLI `--color --patch` formatters), any deleted SQL/Lua `-- comment` or YAML `---` line (`--- ...`) or added `++i` (`+++i`) inside a hunk matched `isPatchHeader`, dimming the line and killing syntax highlighting for the rest of the hunk; `patchFirstLine` (which checks line 1 for shebangs) could falsely match ` +1,` inside a hunk's function-context header; and `StripANSI` always allocated even on plain text and missed OSC hyperlinks and non-letter ECMA-48 CSI final bytes.
  - *The fixes:* parsed hunk line counts (`parseHunkCounts`) so `paintFile` and `paint` never mistake code lines inside an active hunk for file headers; restricted `patchFirstLine` to the range between `@@ ` and ` @@`; and added a zero-alloc plain-text fast path plus full ECMA-48 CSI (`0x40..0x7E`) and OSC (`BEL` / `ST`) stripping to `StripANSI`.

- **Closed deep edge-case bugs across embeds, markup, heredocs, JSX, interpolations, and language tables**
  - *Embedded regions & HTML/XML:* added multi-line `<script\n setup\n lang="ts"\n>` and multi-line self-closing `<script ... />` tracking (`embedState.openTag`), inline `<?php`/`<?=`/`<%=` embeds inside open HTML attribute strings, quote-aware full-boundary attribute matching (so `data-type` no longer matches `type` and `LANG="ts"` matches case-insensitively), tag-name boundary checks on closers (so `</scripting>` no longer closes `<script>`), quote-aware HTML comment skipping, HTML prose apostrophe protection (quotes only open inside tags, and multiline attribute strings preserve tag state), HTML character entities (`&amp;`, `&#123;`, `&#x20;`), nested/quoted Vue mustaches (`{{ { a: "}}" } }}`), Markdown 4+-backtick fences and CommonMark inline code spans (```` ```code``` ````), and `***bold italic***` emphasis that skips inline backticks.
  - *Heredocs:* zeroed cleared heredoc slots in `heredocSet.close` so `Builder.Context` deduplication stays active after closed heredocs; stopped HCL heredocs from honouring `\$` and added `$${` escaping; supported PHP 7.3+ trailing code and `?>` on closing lines (`EOT . "!"; ?>`) plus lowercase PHP delimiters; allowed shell FD prefixes (`0<<EOF`), balanced arithmetic parens (`if (( n > 0 )); then cat << EOF`), hyphenated words (`<<END-OF-FILE`), and Ruby/Perl backtick heredocs (`` <<`CMD` ``).
  - *JSX, regexes, & multiline interpolations:* recognised TypeScript 5.0 `<const T>` and `<T = Default>` generics; fixed `exprOKAt` / `exprOKAfter` to skip inline `/* ... */` comments, allow Ruby/Perl `=~ /re/`, reject postfix `++`/`--` before `/` (`a++ / 2 + b / 3`), and reject property-accessed keywords (`router.delete<User>()`); made JSX attribute strings treat backslashes as literal per the JSX spec (`<div title="C:\">`) and allow hyphenated attributes (`data-testid`); guarded JSX nesting depth before pushing frames; stopped quotes inside unclosed multiline interpolations (`scanString` / `scanRaw`) from prematurely closing outer strings; made `scanMultilineInterpClose` respect each language's actual comment syntax (`#` vs `//` vs `/* */`); restricted Python `!r`/`!s`/`!a` conversion splits to Python; and handled C# `?[`.
  - *Language-level accuracy & new `heex` table:* added a dedicated 69th table (`eexLang`) for Elixir EEx / Phoenix HEEx templates (`.eex`, `.heex`); added `printf` format verbs (`LitPrintf`, excluding space flags and URL `%20`/`%2F` false positives) and Rust `format!` placeholders (`LitBraceFmt`, excluding JSON literals); added Shell `"${#arr[@]}"` / `"${path##*/}"` brace expansion without `#` comment corruption, `$'...'` ANSI-C strings, and `FOO=bar` assignment keys (without flagging `--flag=val`); added Go `//go:build` / `//go:embed` / `//+build` directives, standalone embedded types (`\tsync.Mutex`), `map[pkg.K]` / `func(pkg.T)` type lists, and fixed Go struct literal fields (`S{ Field: m.Width }`); added Rust `r#ident` raw identifiers, `#[path::attr]` paths, turbofish `::<T>()`, `self` keyword, and multiline `"..."` strings; added JS/TS `#private` fields/methods, optional calls `fn?.()`, multiline keyword object keys (keeping `switch` `default:` a keyword), TS optional properties `name?: T`, and TS 5 keywords; added Ruby `@ivar` / `@@cvar`, PHP `{$obj->prop}`, Nix `''\n`, PowerShell `` `0 `` vs `` `u{...} ``, CSS `!important`, case-insensitive units (`10PX`, `60hz`), SCSS `$vars`, and `--gray-100` hyphen-digit identifiers; added YAML `---`/`...`, `&anchor`, `*alias`, `!!tag`, strict `:` mapping keys (keeping URLs clean), sequence-item block-scalar indentation, and CRLF blank lines; added TOML `[section]` / `[[array]]` headers and triple-quoted strings; added PostgreSQL `$$...$$` / `$tag$...$tag$` strings, SQL `Types`, and expanded SQL keywords; fixed Dockerfile line-start instructions and heredocs, Makefile `$<`/`$@`/`$(VAR)` and hyphenated targets, Swift multi-line raw `#"""..."""#`, C++ wide raw strings (`LR"`, `u8R"`) and C++20 keywords/types, Nim `r"..."`/`r"""..."""`, Kotlin raw `"""..."""`, D non-nesting `/* */` vs nesting `/+ +/`, Elm/Julia/F# character literals (protecting `x'`, `A'`, `'a`), Scala type ascriptions (removing `Atoms`), Objective-C bare variable names, Batch case-insensitivity and quotes, INI `#hex` values, decorative `////` banners, C `/*|` comments, `#error`/`#warning` messages, and expanded filename/versioned-shebang detection (`Justfile`, `Jenkinsfile`, `Podfile`, `BUILD.bazel`, `.env.*`, `Makefile.*`, `.eslintrc`, `ruby3.2`, `lua5.4`, `perl5`, `node20`).

---

### deep audit round 3 — adversarial accuracy hardening, integration fixes, and conformance suite

- **Fixed critical `diffview`, CLI patch, and WASM integration bugs**
  - *Folded rows (`sourceAt`):* `Model.sourceAt` (the helper in `diffview` that maps a screen row to its file's syntax index) now translates display row indices through `logicalAt` (the helper that maps visible rows past folded sections to logical rows) so folding a file or note in All-Changes or Commit view never shifts files below it onto an earlier file's syntax index.
  - *Huge non-paged diffs & per-side state resets (`buildWindowIndex`, `buildIndex`, `Builder.ResetOld` / `ResetNew`):* `buildWindowIndex` (the on-demand windowed syntax indexer for >50k-line files) now searches and bounds on the requested side's line numbers and skips non-code rows (`diff.Note`, `diff.NoNewline`), preventing premature loop exits under line-number drift. Both `buildIndex` and `buildWindowIndex` now reset line-tracking counters at hunk headers and call `Builder.ResetOld` or `Builder.ResetNew` (which clear only one side's open multiline state) on single-side gaps so Deletion→Addition transitions never wipe an active old-side multiline comment or string mid-hunk.
  - *Tab widths & WASM code HTML (`rowWidth`, `columnByte`, `scanLines`, `HighlightCode`):* aligned tab expansion to 4 cells across ANSI painting, horizontal width measurement (`rowWidth` and `scanLines`), mouse drag selection (`columnByte`), and the WASM showcase (`#syn`). Rewrote `HighlightCode` (the browser WASM syntax-showcase renderer) to emit HTML directly using pre-cached CSS per token class so literal Unicode glyphs (`▀`, `☐`) and literal ESC bytes inside highlighted source code are never mutated.
  - *CLI `--color --patch` (`output.go`):* lines longer than 2,048 bytes now advance scanner state via `SkipOld`/`SkipNew`/`SkipContext` (which track multiline strings/comments without storing tokens) instead of breaking downstream highlighting; `filePatch` (which renders a parsed file's unified patch) no longer emits `diff --git a//dev/null` on added or deleted files; and both `patchFirstLine` (CLI shebang reader) and non-paged `firstSourceLine` (TUI shebang reader) prefer new-side line 1 over a deleted old line 1.

- **Eliminated file-corrupting lexer, embed, JSX, and heredoc traps**
  - *Non-greedy operator coalescing:* `lineJS` (the main code scanner) and `lineMarkup` (the HTML/XML/Vue/Svelte/HEEx scanner) now stop operator runs before language-specific triggers, fixing HTML closing tags and comments glued to punctuation (`<p>Hello!</p>`, `<div a=/>`), comments glued to operators (`a=/* c */1`, `x+// c`, `x=1+--c`), compact JSX (`items.map(x=><Item/>)`), compact regexes (`const re=/foo/g;`, `!/^foo/`), heredocs (`x=<<EOF`), atoms (`x==:ok`), CSS variables (`color:--accent`), Markdown emphasis (`foo-**bar**`), and JS/TS ternaries (`cond?!a:b`, `cond ? a :-b`, plus `;` clearing ternary depth for `[string?]`).
  - *Markdown, Shell, TSX, & quotes:* restricted Markdown triple-backtick fences in `lineJS` to start-of-line positions so mid-line ```` ``` ```` prose cannot invert subsequent code blocks; handled bare Shell/Dockerfile escaped quotes (`\'`, `\"`) and gave multiline `$'...'` ANSI-C strings their own `RawShellAnsiC` (raw-string resume kind) state; recognised TSX generic function types (`<T>(x: T) => T`) without breaking `<p>(note)</p>`, tracked multiline JSX component generics (`<Table<\n UserRow\n> data={rows} />`), preserved the "expression may follow" flag (`stateExpr`) across blank and comment-only lines via `exprCarry` (which determines whether the next line can start a regex or JSX tag), and added HTML entity highlighting inside JSX text; parameterized `findQuoteClose` (the inner-quote matcher) with the caller's real escape character (fixing JS nested `` `a ${`b \` } c`} d` ``, HTML `<script data-re="foo\">`, and TOML `[a.'C:\']`); skipped inline comments inside `scanInterpClose` and `mustacheClose` (the balanced interpolation/mustache finders); closed 4–5 quote triple endings (`"""He said "hi""""`); gated HCL `$${` escaping via `LitHCL` (a literal-style flag) for both double-quoted strings and heredocs; tightened PHP heredoc closer matching (`    SQL query failed`) and Ruby `<<` append guards (`items[0]<<"hello"`).
  - *Embeds & HEEx:* `openAt` (the embedded-region opener matcher) only enforces identifier boundaries after name-ending openers (fixing `<?=foo()?>`, `<%=user.name%>`, `<%end%>`); added `<%#` comment embeds plus `<.component>`, `<:slot>`, and `{@assign}` highlighting to `eexLang` (the Elixir EEx / Phoenix HEEx table); taught `findEmbedClose` (the embedded-region terminator scanner) about `//`/`#` comments, comment embeds, and open multiline strings; blocked `<script>`/`<style>` openers inside HTML attribute values (`<input placeholder="<script>">`), CDATA sections, and open multiline attribute strings inside `<script\n ...>`.

- **Language table, heuristic, `Detect`, `shebang`, and hot-path speed upgrades**
  - *Language tables & heuristics:* fixed range/tuple dots (`0..10`, `pair.0.1` via `dotStartsFloat`, which guards leading-dot floats); fixed raw triple strings on Scala/Nim/F# via `LitRawTriple` (a literal-style flag), Elm multiline `"""`, Nix non-nesting `/* */`, Vim `''` single quotes, Nginx strings/`$vars`, CSS unquoted `url(https://...)`, SCSS `$primary-color`, Assembly case-insensitivity (`NoCase`), AWK start-of-line regexes, Objective-C `true`/`false`, Batch `REM` comments, Crystal `*` operators + atoms/heredocs/ivars, Java/C#/Groovy primitive types, Julia `nothing`, F# `@"..."`, PureScript chars/triple strings, PHP/Ruby multiline strings, Dockerfile `ONBUILD`/`HEALTHCHECK`, C/C++ `L"..."`/`u8"..."`, Rust/TS generic trait and object constraints in `skipGenericArgs` (the balanced `<...>`/`[...]` stepper), YAML apostrophes/URL `&`/anchor-before-`|`, class/struct/Lisp/dot-type heuristics, lowercase URL `%2f` guards, `Builder.emit` (the token-packing writer) clamping for >16,383-byte spans, and `Index.Bytes` (memory-footprint accounting) struct overhead.
  - *`Detect` & `shebang`:* hardened `Detect` (file-to-language lookup) with case-insensitive filenames/prefixes, both `/` and `\` path separators, `.gitconfig`/`.editorconfig`/`.mdx`/`.json5`/`.just`/`.envrc` support, and expanded `fenceTag` (Markdown code-fence language lookup) aliases; hardened `shebang` (first-line `#!` parser) to scan from `#!`, skip `env` flags and `VAR=val` tokens, and stop at the first non-`env` executable.
  - *Hot-path lexer optimizations:* deferred `precededByTypeDecl` (the helper checking whether a `(`-followed name is a `class`/`struct` declaration rather than a call) inside `classify` (the identifier classifier) so it only runs when `(` actually follows, added an early plain-return for lowercase identifiers that cannot be constants or types, and added tight fast paths in `scanString` (the single-line string scanner) using SIMD `strings.IndexByte` for escape-free strings and branch-trimmed loops for standard strings.

- **Added Sublime Text / Tree-sitter conformance runner and industrial benchmark suite**
  - Ported the Sublime Text (`syntax_test_*`) / Tree-sitter (`test/highlight/`) column-assertion format 1:1 to Go (`TestSyntaxConformance`, which parses inline `^`/`<-`/`!` marker comments and verifies exact token classes across 13 annotated multi-language files with 168 column-level assertions).
  - Added `industrial_bench_test.go` (measuring real MB/s, lines/s, files/s, and allocations across twig's own `syntax.go`, 1.18 MB `checker.ts`-scale TypeScript, 300 KB `jquery.js`-scale JavaScript, all polyglot fixtures, realistic diff `Builder` workloads, mixed-repo language detection, and pathological ReDoS/minified-bundle stress tests).

---

### deep audit round 4 — verbatim upstream corpora (Tree-sitter, Sublime Text, `vscode-textmate`, `syntect`) & peak hot-path speed

- **Imported verbatim upstream conformance and benchmark corpora**
  - *External Test262-style conformance scoreboard (`upstream_conformance_test.go`):* added `TestUpstreamTreeSitterConformance` (running 95 unmodified official `tree-sitter/*` and `nvim-treesitter` highlight test files with 3,649 assertions) and `TestUpstreamSublimeConformance` (running 137 unmodified official `sublimehq/Packages` `syntax_test_*` files across 35 languages with 119,968 assertions), mapping upstream scopes onto twig's 15 token classes with transparent reporting of unmapped AST/meta scopes and automated regression floors.
  - *Verbatim `vscode-textmate` & `syntect` benchmark suites (`BenchmarkUpstreamVSCodeTextMate`, `BenchmarkUpstreamSyntect`):* added all 8 exact official benchmark files from `microsoft/vscode-textmate` (`jQuery v2.0.3`, `Bootstrap CSS v3.1.1`, `vscode.d.ts`, `JavaScript.tmLanguage.json`, and all four minified stress files) plus `trishume/syntect`'s real `parser.rs`, `jquery.js`, and `highlight_test.erb`.

- **Fixed file-swallowing bugs caught by the verbatim upstream suites**
  - *Single-line strings bleeding across line breaks (`lineJS`, `stringContinues`):* `lineJS` (the main code scanner) previously carried any unclosed string across line breaks without checking `StringRule.MultiLine`, so a single unmatched quote in C, C++, Objective-C, D, Lisp, Perl, or Go could swallow the entire rest of a file. Added `stringContinues` (which checks for an odd run of trailing escape backslashes) so single-line strings only carry across lines on an explicit backslash continuation (`"hello \`).
  - *Heredoc edge cases (`parseHeredoc`, `rubyAppendReceiver`):* blocked Git merge-conflict markers (`<<<<<<< HEAD`) and shell here-strings (`<<<`) from opening heredocs; allowed dots inside POSIX shell heredoc delimiters (`heredoc=<<__HERE.DOC-TAG__`); rejected Perl bitshifts with space before an unquoted word (`$var = << _EOD_`); and added `rubyAppendReceiver` (which checks for an ordinary variable or `?`/`!`-suffixed method receiver before plain `<<`) so Ruby array appends (`bar <<string`, `foo? <<"string"`) stay operators.
  - *Language-specific literals, doc blocks, and HTML unquoted values:* added Ruby character literals (`?a`, `?\"`, `?\'`, `?*`) and `=begin`/`=end` doc blocks, Perl POD documentation blocks (`=pod`/`=head1`..`=head4`/`=begin` closed by `=cut`/`=end`), Common Lisp nested `#| ... |#` block comments and `#\<char>` character literals (`#\"`, `#\Space`), HTML unquoted attribute values (`<div onclick=tap>`, `<img title=foo"/>`) in `lineMarkup` (the markup scanner), and missing standard keywords/booleans in C#, C++20, Scala 3, SQL/PostgreSQL, and YAML 1.2.

- **Beat Round 2's peak speed across every core benchmark**
  - *Inlined `prepared()` & per-byte keyword length filter (`wordLenMask`, `wordHash`):* gave `Language.prepared` (the lookup-table accessor) an `atomic.Bool` fast path that inlines to a single load, fixed `wordHash` (the keyword hash function) to fold upper product bits into the low mask bits to eliminate bucket clustering, and replaced min/max/first-byte checks with `wordLenMask` (a 256-entry length bitmask) plus an inline lowercase non-keyword fast-reject in `lineJS` and `identContTable` (a direct boolean identifier table) — eliminating `lookupWord` overhead for ~80% of identifiers.
  - *Zero-`sync.Once` two-phase packed-`uint64` `Detect`:* moved detection-table setup into package `init`, split `Detect`'s backward scan into an extension phase (packing `<= 8`-byte lowercased extensions into one `uint64` register for single-instruction lookup in `detectExt64Tab`) and a tight separator-only basename phase, guarded by `detectFileLenMask` (a per-first-byte filename length mask).
