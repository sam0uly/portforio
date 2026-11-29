---
title: installation
slug: installation
section: getting started
order: 2
sha: 2b8d4e0
accent: leaf
lead: One ~11 MB static Go binary, built with CGO_ENABLED=0 and no external runtimes.
description: Install twig via go install, GitHub Releases, Linux packages, or from source.
art: twig-fork-right
---

## requirements

- **Runtime**: `git` on `PATH`. Every syntax table is embedded in the binary: no `libgit2`, no external highlighter, and no grammar files.
- **Source build or `go install`**: Go `1.27.3` or newer.

## go install

```sh title="terminal"
go install samouly.fun/twig@latest
```

The binary installs to `$GOBIN` (or `$GOPATH/bin`, default `~/go/bin`). Keep that directory on `PATH`.

## github releases

Prebuilt archives for every tag live at `https://github.com/sam0uly/twig/releases`.

| target | format | filename |
| --- | --- | --- |
| `linux/amd64` | `.tar.gz` | `twig_<version>_linux_amd64.tar.gz` |
| `linux/arm64` | `.tar.gz` | `twig_<version>_linux_arm64.tar.gz` |
| `darwin/amd64` | `.tar.gz` | `twig_<version>_darwin_amd64.tar.gz` |
| `darwin/arm64` | `.tar.gz` | `twig_<version>_darwin_arm64.tar.gz` |
| `windows/amd64` | `.zip` | `twig_<version>_windows_amd64.zip` |
| `windows/arm64` | `.zip` | `twig_<version>_windows_arm64.zip` |
| `freebsd/amd64` | `.tar.gz` | `twig_<version>_freebsd_amd64.tar.gz` |
| `freebsd/arm64` | `.tar.gz` | `twig_<version>_freebsd_arm64.tar.gz` |

Each archive contains `twig` (`twig.exe` on Windows), `LICENSE`, and `README.md`. On Unix:

```sh title="terminal"
tar -xzf twig_<version>_linux_amd64.tar.gz
install -m 0755 twig ~/.local/bin/twig
```

## linux packages

Releases also include `.deb`, `.rpm`, and `.apk` packages that install `/usr/bin/twig`.

```sh title="debian / ubuntu"
sudo dpkg -i twig_<version>_linux_amd64.deb
```

```sh title="fedora / rhel / suse"
sudo rpm -Uvh twig_<version>_linux_amd64.rpm
```

```sh title="alpine"
sudo apk add --allow-untrusted twig_<version>_linux_amd64.apk
```

## verifying downloads

Every release publishes a SHA-256 manifest (`checksums.txt`) and GitHub build provenance attestations for `.tar.gz` archives, `.zip` archives, and `checksums.txt`.

```sh title="terminal"
sha256sum -c --ignore-missing checksums.txt
```

On macOS, run `shasum -a 256 -c --ignore-missing checksums.txt`.

Verify build provenance with the GitHub CLI:

```sh title="terminal"
gh attestation verify twig_<version>_linux_amd64.tar.gz --repo sam0uly/twig
```

> [!FYI] attesting packages via checksums.txt
> Attestations attach directly to `*.tar.gz`, `*.zip`, and `checksums.txt`. For `.deb`, `.rpm`, or `.apk` packages, attest `checksums.txt` with `gh attestation verify checksums.txt --repo sam0uly/twig`, then verify the package against it with `sha256sum`.

## building from source

Build with [Task](https://taskfile.dev) or plain Go:

```sh title="with task"
git clone https://github.com/sam0uly/twig.git
cd twig

task               # trimmed release build, version stamped from git
task install       # build and install onto your Go binary path
task build:debug   # unstripped binary with full debug info (-gcflags "all=-N -l")
```

```sh title="with plain go"
CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o twig .
```

### version stamping

Release builds and `task` stamp version metadata via `-ldflags`:

```sh title="ldflags"
-s -w
-X samouly.fun/twig/internal/version.Version=<version>
-X samouly.fun/twig/internal/version.Commit=<commit>
```

Without those flags (such as `go install` or plain `go build`), twig falls back to `debug.ReadBuildInfo()`:

- Tagged module versions (`go install samouly.fun/twig@v...`) drop the leading `v`; untagged pseudo-versions are ignored in favour of the commit hash.
- `vcs.revision` provides the 12-character short commit, and `vcs.modified=true` appends `+dirty`.
- Without a release tag or module version, version defaults to `dev`.

---

## sanity check

```sh title="terminal"
twig --version
twig
```

Unstaged edits open on the first changed file; a clean tree shows the pixel bonsai until you save. Continue to [cli & commands](./03-cli-usage.md).
