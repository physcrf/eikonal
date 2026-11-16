# Convenience entry points.  The real gate is dev/check-all.sh; this file only
# gives humans and local hooks one command per scope.

SHELL := /bin/bash

.PHONY: check docs audit audit-only gate-status foundation-status test test-fast workspace packages typesetting-test style size swallowing collisions invariants clean archive release-check release-facts

# Fast: style + eikonal dependency closure + build.
check: style typesetting-test
	./dev/check-all.sh

# Documentation drift checks (also run by the full gate).
docs:
	python3 tools/check-doc-facts.py
	python3 tools/check-doc-links.py
	python3 tools/check-retired-terms.py

# Full eikonal gate: check + all headless audits.
audit:
	./dev/check-all.sh --full

# Only the audits matching a glob, e.g. `make audit-only ONLY='chat-*'`.
audit-only:
	@test -n "$(ONLY)" || { echo "用法: make audit-only ONLY='chat-*,layout-*'"; exit 2; }
	./dev/check-all.sh --only '$(ONLY)'

# 门禁状态速查：锁、i/N 进度、日志尾巴、编译活跃度。
gate-status:
	./dev/gate-status.sh

# F1 浸泡周检：latest gate/nightly/mutation + 冻结面 churn。
foundation-status:
	./dev/tools/foundation-status.sh

# Integration check: also loads the whole eikonal.harness core/host umbrellas.
workspace:
	./dev/check-all.sh --workspace

packages:
	./dev/check-package-repos.sh

style:
	python3 tools/check-style.py --tracked

# LF1 文件大小 ratchet（Phase 5）：allowlist 只减不增。`check` 经
# dev/check-all.sh 已经跑到它；这个目标用来单独跑。
size:
	python3 tools/check-file-size.py

# Q2-B1：ignore-errors 棘轮（per-file allowlist 只减不增）。`make check` 经
# dev/check-all.sh 已经跑到它；`--write` 只下调/删除条目。
swallowing:
	python3 tools/check-error-swallowing.py

# 纯层快速套件（Q2-B2）：document 协议 + typesetting，in-image、无 CLIM，秒级。
# 改纯层先跑它；`--full` 不因此减少断言。预算默认 5s（超了只提示）。
test-fast:
	@start=$$(date +%s%N); \
	TEST_FAST_BUDGET_MS=$${TEST_FAST_BUDGET_MS:-5000} \
		sbcl --non-interactive --load dev/test-fast.lisp; code=$$?; \
	end=$$(date +%s%N); \
	echo "test-fast 墙钟：$$(( (end - start) / 1000000 )) ms"; \
	exit $$code

# 宏/函数同名检查（0 对是正常；命中就是加载顺序覆盖事故）。
collisions:
	python3 tools/check-name-collisions.py

# Q2-C3：承重提交的 Invariant/Verified trailer 统计。`make check` 经
# dev/check-all.sh 已经跑到它（现在只告警）；`--strict` 是达标后的门禁形态。
invariants:
	python3 tools/check-commit-trailers.py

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

# 发布前的事实核对（Q1-D4）：版本/tag/CHANGELOG/发布说明/API/包清单/文档链接/验证记录。
release-facts:
	python3 tools/check-release-facts.py --verbose

# Everything a release needs, in the order the docs quote them.
release-check: release-facts check audit packages workspace archive

clean:
	rm -rf _eikonal-fasl/user-cache
