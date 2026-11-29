# Convenience entry points.  The real gate is dev/check-all.sh; this file only
# gives humans and local hooks one command per scope.
#
# 2026-11-23 收缩：
#   make check        日常回归门（约 30–40s）：结构 + 构建 + quick-core.txt 的 3 条审计。
#   make audit-weekly 周检/发版：--full 8 条核心审计。
#   记账类（style/棘轮/trailer/doc-facts/链接/退役词）不再进门禁；需要时手动跑。

SHELL := /bin/bash

.PHONY: check check-quick docs audit audit-weekly audit-only gate-status test test-fast test-full workspace packages packages-fresh typesetting-test style size swallowing collisions invariants hooks clean archive release-check release-facts warnings warnings-update package-boundary package-boundary-update editor-api-consumers editor-api-consumers-update editor-api-consumers-report boundaries

# editor.api 的消费者棘轮：没有 :import-from / alias / 限定引用的 export 只减不增。
editor-api-consumers:
	python3 tools/editor-api-consumers.py

editor-api-consumers-update:
	python3 tools/editor-api-consumers.py --write

# 只打印 dead export 的前缀分组，不检查基线。
editor-api-consumers-report:
	python3 tools/editor-api-consumers.py --report

# 包边界棘轮（手动；秒级）：每个包的 exports / :use / local nicknames 只降不升。
package-boundary:
	python3 tools/package-boundary.py

package-boundary-update:
	python3 tools/package-boundary.py --write

# 三条静态边界棘轮一次跑完：::/私有 import/export、包导出面、editor.api 消费者。
boundaries:
	python3 tools/check-internal-references.py
	python3 tools/package-boundary.py
	python3 tools/editor-api-consumers.py

# 编译器 warning 棘轮（手动；强制重编译编辑器，几分钟，不进 make check）。
# 基线在 dev/compiler-warnings.sexp；只有总数下降后才跑 warnings-update 下调。
warnings:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/tools/compiler-warnings.lisp

warnings-update:
	SDL_VIDEODRIVER=offscreen EIKONAL_WARNINGS_UPDATE=1 sbcl --non-interactive --disable-debugger \
		--load dev/tools/compiler-warnings.lisp

# 纯层 typesetting 测试保留为独立目标；日常门禁不再重复跑它。
check:
	./dev/check-all.sh --quick

check-quick: check

# 周检/发版前的全量门禁；`make test` 保留为它的别名（老习惯）。
audit-weekly: audit

# 文档链接/退役术语（手动；2026-11-23 起不再进门禁）。
# count/version 对账的 check-doc-facts 已退役，避免每改一个数就修文档。
docs:
	python3 tools/check-doc-links.py
	python3 tools/check-retired-terms.py

# 周检/发版：8 条核心审计（--full）。
audit:
	./dev/check-all.sh --full

# Only the audits matching a glob, e.g. `make audit-only ONLY='chat-*'`.
audit-only:
	@test -n "$(ONLY)" || { echo "用法: make audit-only ONLY='chat-*,layout-*'"; exit 2; }
	./dev/check-all.sh --only '$(ONLY)'

# 门禁状态速查：锁、i/N 进度、日志尾巴、编译活跃度。
gate-status:
	./dev/gate-status.sh

# Integration check: also loads the whole eikonal.harness core/host umbrellas.
workspace:
	./dev/check-all.sh --workspace

packages:
	./dev/check-package-repos.sh

# 清掉同级包 fasl 再跑；过期 fasl 会伪装成 class/slot 回归。
packages-fresh:
	EIKONAL_PACKAGES_FRESH=1 ./dev/check-package-repos.sh

internals:
	python3 tools/check-internal-references.py

style:
	python3 tools/check-style.py --tracked

# 装 git 钩子（commit-msg）：承重提交缺 Invariant/Verified 时在写提交那一刻
# 就拒绝，而不是等三天后的门禁。装一次即可，钩子是仓库内的脚本。
hooks:
	./dev/install-hooks.sh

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

# `make test` 是周检（--full）的别名；日常请用 `make check`。
test: audit
test-full: audit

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
