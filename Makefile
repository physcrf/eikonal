# eikonal.export: 独立测试入口。
SBCL ?= sbcl
BOOTSTRAP := ../eikonal/dev/bootstrap.lisp

.PHONY: test test-latex example

test:
	$(SBCL) --non-interactive \
	  --eval '(load "$(BOOTSTRAP)")' \
	  --eval '(handler-bind ((warning (function muffle-warning))) (asdf:test-system "eikonal.export"))'

test-latex:
	SDL_VIDEODRIVER=offscreen $(SBCL) --non-interactive \
	  --eval '(load "$(BOOTSTRAP)")' \
	  --eval '(handler-bind ((warning (function muffle-warning))) (asdf:test-system "eikonal.export/latex/tests"))'

example:
	$(SBCL) --non-interactive --load examples/export-sample.lisp
