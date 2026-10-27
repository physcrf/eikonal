NAME := markdown
VERSION := 0.1.0
SBCL ?= sbcl
TESTS := tests/check-markdown.lisp tests/check-markdown-structure.lisp

.PHONY: test dist clean

test:
	for f in $(TESTS); do $(SBCL) --non-interactive --load $$f || exit 1; done

dist:
	rm -rf dist/$(NAME)-$(VERSION)
	mkdir -p dist/$(NAME)-$(VERSION)
	cp -R eikonal-package.sexp *.asd *.lisp README.md LICENSE tests dist/$(NAME)-$(VERSION)/

clean:
	rm -rf dist
