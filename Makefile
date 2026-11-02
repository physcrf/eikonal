# Convenience entry points.  The real gate is dev/check-all.sh; this file only
# gives humans and local hooks one command per scope.

SHELL := /bin/bash

.PHONY: check audit test workspace packages typesetting-test style size clean archive release-check

# Fast: style + eikonal dependency closure + build.
check: style typesetting-test
	./dev/check-all.sh

# Full eikonal gate: check + all headless audits.
audit:
	./dev/check-all.sh --full

# Integration check: also loads the whole eikonal.harness core/host umbrellas.
workspace:
	./dev/check-all.sh --workspace

packages:
	./dev/check-package-repos.sh

style:
	python3 tools/check-style.py --tracked

# LF1 文件大小 ratchet（Phase 5）：allowlist 只减不增。release-check 已带；
# 日常 `check` / dev/check-all.sh 等当前 GUI/document WIP 落地后再接（见 LF1 §8）。
size:
	python3 tools/check-file-size.py

# ASDF users can also run: (asdf:test-system "eikonal.editor").
typesetting-test:
	sbcl --non-interactive \
		--eval '(load "dev/bootstrap.lisp")' \
		--eval '(asdf:test-system "eikonal.typesetting")'

test: audit

# Build the six-package archive against this checkout and install it in a
# throwaway Quicklisp prefix (dev/build-package-archive.sh).
archive:
	./dev/build-package-archive.sh

# Everything a release needs, in the order the docs quote them.
release-check: size check audit packages workspace archive

clean:
	rm -rf _eikonal-fasl/user-cache
