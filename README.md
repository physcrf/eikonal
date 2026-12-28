<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="documentation/assets/brand/eikonal-empty-on-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="documentation/assets/brand/eikonal-empty-on-light.png">
    <img alt="eikonal — resolved into view — Common Lisp · CLIM · Harness" src="documentation/assets/brand/eikonal-empty-on-light.png" width="360">
  </picture>
</p>

<p align="center"><strong>An Emacs-like, document-first editor written in Common Lisp<br>— and a self-development workbench powered by eikonal.harness.</strong></p>

<p align="center">English | <a href="README.zh-CN.md">简体中文</a></p>

> **v1.0.0 — unstable / breaking development.**  
> This version number is a release marker, not a stability promise. APIs, file
> formats, dependency combinations, and interface behavior may change without
> compatibility shims.

## What is eikonal?

eikonal is a document-first editor: a document is a sequence of Lisp nodes
(text, rich text, images, math, links, and blocks), and the GUI is a projection
of that document. `.eikon` files and Markdown share the same underlying document
model.

The editor includes rich-text and Markdown rendering, tables, inline
mathematics, images, links, collapsible blocks, and frame-level tabs for
buffers and document pages. Its chat/agent surface is
provided by the separate `eikonal.harness` checkout. eikonal is also built to
develop itself: in the default run it hosts an agent from that checkout in the
same Lisp image, and the agent can inspect, edit, compile, load, and test the
editor's own source through a guarded live-development loop. `eikonal.harness`
is therefore the default chat/agent backend, not an optional add-on. Markdown,
math, image, and sketch support ship inside this repository.

The GUI is built on a trimmed CLIM/Silex fork with an SDL3 backend
(`eikonal.clim`). The project targets 64-bit SBCL on Linux.

## Screenshot

![eikonal editor with a math document and chat panel](documentation/assets/screenshots/editor-chat.png)

The editor showing a math document next to the chat panel.

## Self-development and the harness

The default mode is a **self-development workbench**:

- `./run.sh` loads `eikonal.harness` and starts the self-development loop. The
  agent runs in the editor's own SBCL image with the `runtime-dev` tool surface
  (live-image inspection, editing, evaluation, compilation, probes, and restart
  requests). `./run.sh --lite` uses `runtime-dev-lite`.
- `eikonal.harness` is a separate Common Lisp project. It provides the agent
  loop, tool registry, session persistence, LLM adapters, sandbox/permissions,
  and the standard/minimal boot trees. See the
  [eikonal.harness README](https://github.com/physcrf/eikonal.harness/blob/master/README.md)
  for the agent runtime itself.
- Self-modification is guarded: the boundary and audit trail live in
  `eikonal.selfmod`; structural changes can request a restart and are verified
  after the image restarts. A windowed launch runs under
  `dev/self-supervisor.sh` by default: it waits for the agent turn to finish,
  the worker flushes autosave/continuation state before exiting, and the new
  image can continue verification with `M-x resume-restart-verification`. See
  [self-modification.md](documentation/self-modification.md).
- Ordinary editing without the loop is `./run.sh --no-dev`; running without the
  harness/chat backend is `EIKONAL_CHAT=0 ./run.sh --no-dev`.

The default mode is a development tool, not a sandbox. Read the security note
below before opening untrusted documents or running it in an untrusted
environment.

## Requirements

- 64-bit SBCL
- Quicklisp
- SDL3 runtime, version 3.4.2 or newer
- Linux (the first tested environment)
- `eikonal.clim` checkout (required GUI)
- `eikonal.harness` checkout (default chat and self-development agent runtime)

Fontconfig/FreeType fonts and the system libraries required by SDL3 are
described in the [runbook](documentation/runbook.md).

## Quick start

The public repositories must sit side by side. The default Quicklisp
`local-projects` directory is a convenient parent:

```sh
mkdir -p ~/quicklisp/local-projects
cd ~/quicklisp/local-projects
git clone https://github.com/physcrf/eikonal.git
git clone https://github.com/physcrf/eikonal.clim.git
git clone https://github.com/physcrf/eikonal.harness.git
cd eikonal
./run.sh
```

`eikonal.clim` is the required GUI/CLIM checkout. `eikonal.harness` is the agent
runtime behind both chat and the default self-development loop; clone it for the
default workflow. Markdown and image support are already part of `eikonal`, so
no additional checkout is required.

If you want to use another parent directory, point Quicklisp at it or place the
three checkouts there. The sibling layout is required: the default `./run.sh`
expects `../eikonal.clim` and `../eikonal.harness`. Only
`EIKONAL_CHAT=0 ./run.sh --no-dev` runs without the harness.

The default `./run.sh` starts the self-development loop (`EIKONAL_DEV=1`, harness
profile `standard`, chat mode `runtime-dev`); see
[Security and experimental features](#security-and-experimental-features).
For the lite self-development tool surface use:

```sh
./run.sh --lite
```

For ordinary editing without that loop, use:

```sh
./run.sh --no-dev
```

To run without loading the harness/chat backend:

```sh
EIKONAL_CHAT=0 ./run.sh --no-dev
```

## Run modes and configuration

| Command | Purpose |
| :--- | :--- |
| `./run.sh` | Editor + harness chat + self-development loop (`runtime-dev`) |
| `./run.sh --lite` | Self-development loop with the `runtime-dev-lite` tool surface |
| `./run.sh --no-dev` | Editor + harness chat, without the self-development loop |
| `./run.sh --no-supervise` | Window without the restart supervisor; structural changes need a manual restart |
| `EIKONAL_CHAT=0 ./run.sh --no-dev` | Editor only; no harness/chat |
| `EIKONAL_HIDPI=1 ./run.sh` | Use native SDL3 HiDPI scaling |
| `EIKONAL_RUN=0 ./run.sh` | Build and load-check only; do not open a window |

State is kept in `~/.eikonal.d/`. That directory can contain window state,
page positions, and configuration, including credentials used by the chat
backend. Treat it as private user data. More environment settings and system
details are in the [runbook](documentation/runbook.md).

## Security and experimental features

The default `./run.sh` is a **development workbench**, not a hardened sandbox.
It enables the self-development loop, which includes a REPL socket, runtime live
writes, and agent runtime write gates, and it loads `eikonal.harness` and its
tools.

Do not open untrusted documents or point the default self-development mode at
an untrusted environment. Use `./run.sh --no-dev` for ordinary editing, and
`EIKONAL_CHAT=0` if you do not need the chat backend. API credentials and other
secrets belong in environment variables or your local configuration, never in
the repository.

eikonal is under breaking development. There is no production-support promise,
and the default development mode is not recommended as a security boundary.

## Documentation

- [Documentation index](documentation/README.md)
- [Runbook: system requirements, fonts, and runtime notes](documentation/runbook.md)
- [Chat and the harness backend](documentation/chat.md)
- [Self-modification and self-development boundary](documentation/self-modification.md)
- [eikonal.clim README](https://github.com/physcrf/eikonal.clim/blob/master/README.md)
- [eikonal.harness README](https://github.com/physcrf/eikonal.harness/blob/master/README.md)

Design and usage notes are currently mostly in Chinese. This README is the
English entry point; the documentation index points to the current pages.

## Development

From a clean checkout with the sibling repositories present:

```sh
make test        # core checks, pure suites, and documentation links
make test-fast   # fast pure-layer suite
make smoke       # offscreen frame: open, edit, undo, save
make test-markdown
(cd ../eikonal.harness && ./run-tests.sh)   # harness suite
make self-modification                     # self-modification boundary and restart probe
```

These are local checks, not a guarantee that every visual or interactive path
has been exercised. GUI changes should be verified in a real window as well as
with offscreen checks. The runbook covers the full environment and verification
tools.

## License and third-party notices

eikonal and its documentation are licensed under BSD; see
[LICENSE-BSD](LICENSE-BSD). Bundled upstream components keep their own
licenses; see [NOTICE](NOTICE):

- `text-editing/` and `utilities/print-items/`: LGPL-3.0
- `code/eikon/`, `code/markdown/`, `code/math/`: BSD
- `code/math/typesetting/`: MIT

Image and Markdown support are part of the core tree and follow the license of
their directories. `eikonal.clim` is licensed LGPL-2.1+; `eikonal.harness` is
MIT. See the repository files for the exact texts.

Credits include the McCLIM contributors, the ESA application framework, SBCL,
SDL3, and Quicklisp.

## Contributing and support

Issues and pull requests are welcome, but this is a personal project: responses
and merges are not guaranteed. Because the project is still under breaking
development, compatibility with earlier versions is not promised.

This project is developed with **DeepSeek-V41-Flash**.
