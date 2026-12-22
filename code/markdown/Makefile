# eikonal.markdown —— Markdown 主模式包。
#
# make test：交给 ../eikonal/dev/run-package-tests.sh 逐个跑 tests/check-*.lisp。

NAME := markdown
VERSION := 1.0.0
SBCL ?= sbcl
TESTS := $(sort $(wildcard tests/check-*.lisp))

.PHONY: test dist clean

test:
	../eikonal/dev/run-package-tests.sh --repo . --sbcl "$(SBCL)" --mode files

dist:
	rm -rf dist/$(NAME)-$(VERSION)
	mkdir -p dist/$(NAME)-$(VERSION)
	cp -R eikonal-package.sexp *.asd *.lisp README.md LICENSE tests \
	      dist/$(NAME)-$(VERSION)/

clean:
	rm -rf dist
