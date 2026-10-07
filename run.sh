#!/bin/sh
# Build eikonal against the local McCLIM checkout.
#
#   ./run.sh                        # build + load check
#   EIKONAL_RUN=1 ./run.sh          # build and open the editor
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY

# Local secrets live outside the repository: the canonical copy is
# ~/Nutstore/.eikonalrc, symlinked to ~/.eikonalrc (the same pattern as
# ~/.doom.d).  Source it when it is there and export what it sets, so dsh and any
# child process see it whichever directory the editor was started from.
if [ -f "$HOME/.eikonalrc" ]; then
  set -a
  . "$HOME/.eikonalrc"
  set +a
fi

mkdir -p /home/crf/.quicklisp/local-projects/_eikonal-fasl

exec sbcl --non-interactive \
     --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
     --load "$here/run.lisp"
