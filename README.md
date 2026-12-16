# portforio

My second personal site at [samouly.dev](https://samouly.dev).

![Preview of samouly.dev](public/og-image.png)

## Stack

- Elm 0.19 (`Browser.document` + `elm-explorations/webgl`)
- Tailwind CSS v4
- Vite 8 (custom Elm plugin in `vite.config.js`)
- Custom WebGL2 `<grainient-bg>` element for the background shader

Most of the visuals are GPU shaders: a Bayer 8x8 dithered avatar (`src/DitherTop.elm`), an interactive dither wave footer (`src/DitherFooter.elm`), a Bayer dissolve mask for theme switches (`src/BayerMask.elm`), and the two-pass Grainient backdrop (`src/grainient.js`).

## Local development

Requires `elm`, `bun`, `go` and [Task](https://taskfile.dev).

```sh
task deps    # install frontend dependencies
task watch   # Vite on :5173 and the Go API on :8080
```

Open <http://localhost:5173>. Vite proxies `/api` to the Go server, and Task
loads `.env` for the Go process, so `GH_STATS_TOKEN` reaches the GitHub stats
endpoint. Run `task --list` for every task.

Typecheck and build:

```sh
task check
task build
```
