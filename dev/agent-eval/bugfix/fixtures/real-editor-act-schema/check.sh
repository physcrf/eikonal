#!/bin/sh
set -eu
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
  --load dev/probes/check-editor-act-schema.lisp
