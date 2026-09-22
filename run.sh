#!/bin/sh
# Build Second-Climacs against the local McCLIM checkout.
#
#   ./run.sh                        # build + load check
#   SECOND_CLIMACS_RUN=1 ./run.sh   # build and open the editor
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY
mkdir -p /home/crf/.quicklisp/local-projects/_second-climacs-fasl

exec sbcl --non-interactive \
     --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
     --load "$here/run.lisp"
