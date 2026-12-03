# eikonal.markdown —— Markdown 主模式包。
#
# make test：逐个跑 tests/check-*.lisp；任何一个是非零退出，make 就失败。

NAME := markdown
VERSION := 1.0.0
SBCL ?= sbcl
TESTS := $(sort $(wildcard tests/check-*.lisp))

.PHONY: test dist docs clean

test:
	@fail=0; \
	for test in $(TESTS); do \
	  echo "=== $$test ==="; \
	  $(SBCL) --non-interactive --load "$$test" || fail=1; \
	done; \
	if [ $$fail -ne 0 ]; then \
	  echo "=== MARKDOWN-TEST-FAILED ==="; \
	  exit 1; \
	fi; \
	echo "=== MARKDOWN-TEST-OK ($$(echo $(TESTS) | wc -w) files) ==="

dist:
	rm -rf dist/$(NAME)-$(VERSION)
	mkdir -p dist/$(NAME)-$(VERSION)
	cp -R eikonal-package.sexp *.asd *.lisp README.md LICENSE tests \
	      dist/$(NAME)-$(VERSION)/

docs:
	python3 tools/check-doc-links.py

clean:
	rm -rf dist
