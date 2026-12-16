#!/bin/sh
set -eu
sbcl --noinform --disable-debugger --script probe.lisp
