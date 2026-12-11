#!/bin/sh
set -eu
sbcl --noinform --disable-debugger --script test.lisp
