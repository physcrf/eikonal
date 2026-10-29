# Convenience entry points.  The real gate is dev/check-all.sh; this file only
# gives humans and local hooks one command per scope.

SHELL := /bin/bash

.PHONY: check audit test workspace packages typesetting-test style clean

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

# ASDF users can also run: (asdf:test-system "eikonal.editor").
typesetting-test:
	sbcl --non-interactive \
		--eval '(load "dev/bootstrap.lisp")' \
		--eval '(asdf:test-system "eikonal.typesetting")'

test: audit

clean:
	rm -rf _eikonal-fasl/user-cache
