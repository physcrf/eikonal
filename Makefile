# 日常入口。GT1（2026-11-30）：旧的批处理门禁已拆，
# 验证下沉到 in-process `make test` + 活镜像（dev/repl.sh）+ dev/repro/。
# 这里只留一页能干活的命令，不再有锁、scope、周检与报告。
#
#   make test          4 个核心检查文件 + 纯层套件 + 文档引用检查（<10s）；条数以输出为准
#   make test-fast     只跑纯层，秒级；改 document/typesetting 时先跑它
#   make doc-refs      只查当前文档/注释里的失效路径（也随 make test 跑）
#
# 手动工具（按需，不是回归测试）：dev/probes/、dev/repro/（场景库）。

SHELL := /bin/bash

.PHONY: chrome-icons test test-esa test-fast test-markdown doc-refs smoke import-audit startup-budget stop-paths source-checkpoint source-checkpoint-buffer source-checkpoint-buffer-unsaved package-checkpoint permissions focus-writes focus-writes-check focus-port-writes focus-port-writes-check focus-rederive focus-rederive-check cursor-writes cursor-writes-check stop-supervisor supervisor-drill restart-turn stale-turns turn-threads thread-sites focus-writes red-team red-team-live open-latency typing-latency large-edit-latency wiki-backlinks-frame real-corpus soak smex-test packages project-test clean archive typesetting-test repro repro-all agent-eval agent-eval-model agent-eval-preflight agent-eval-model-nightly headless-image-tools core pin font-scopes metrics metrics-compare polish profile cover snap-diff visuals visual-belt self-modification restart-lifecycle supervise tool-surface tool-surface-check normal-check

# 日常：4 个核心检查文件（document model / transaction / paths / api-surface）
# + document/typesetting/chat/focus 纯层套件 + 文档引用检查。无锁、可重复。
test:
	python3 dev/tools/check-doc-refs.py
	sbcl --non-interactive --disable-debugger --load dev/checks/run.lisp

doc-refs:
	python3 dev/tools/check-doc-refs.py

normal-check:
	dev/tools/normal-check.sh

tool-surface:
	sbcl --non-interactive --disable-debugger --load dev/tools/tool-surface.lisp

tool-surface-check:
	EIKONAL_TOOL_SURFACE_CHECK=1 sbcl --non-interactive --disable-debugger \
		--load dev/tools/tool-surface.lisp

# 重建 headless core 镜像：EIKONAL_RUN=0 的构建/子进程会优先用它（3.5s 级）。
# 改了代码后 core 会过期，run.sh 自动回退源码；需要快的时候再 make core。
core:
	sbcl --non-interactive --disable-debugger --load dev/make-core.lisp

# SD1：把三仓的当前 HEAD 写回 dev/deps.sexp（人工 review 后提交）。
# pin 是运行组合的唯一记录，不是装饰；不要用它当门禁。
pin:
	python3 dev/tools/write-pins.py

# CG1.7：ESA 单系统的独立加载/包存在测试（12 个包）。
test-esa:
	sbcl --non-interactive --disable-debugger --load dev/bootstrap.lisp \
		--eval '(asdf:test-system "eikonal.clim.esa")'

# 纯层快速套件（Q2-B2）：document 协议 + typesetting，in-image、无 CLIM、秒级。
# 预算默认 5s（超了只提示）。
test-fast:
	@start=$$(date +%s%N); \
	TEST_FAST_BUDGET_MS=$${TEST_FAST_BUDGET_MS:-5000} \
		sbcl --non-interactive --load dev/test-fast.lisp; code=$$?; \
	end=$$(date +%s%N); \
	echo "test-fast 墙钟：$$(( (end - start) / 1000000 )) ms"; \
	exit $$code

# Markdown 是 core 内容子系统（code/markdown/），但它的检查逐文件跑在独立 SBCL 进程里，
# 不塞进秒级的 make test。改动 markdown 或其依赖时跑这一条。
test-markdown:
	dev/run-package-tests.sh --repo code/markdown --mode files --summary

# LD1.2：按需场景库（不是门禁）。FILE=名字 只跑一个；不带 FILE 跑全部。
repro:
	FILE="$(FILE)" sbcl --non-interactive --disable-debugger --load dev/repro/run.lisp

repro-all:
	FILE= sbcl --non-interactive --disable-debugger --load dev/repro/run.lisp

# AE1：tool-level agent eval（手动，不进 make test；没有 model 数据）。
agent-eval:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger --load dev/agent-eval/run.lisp

# EM1：model-level self-development eval（手动；AE1 的模型侧单独一条命令）。
agent-eval-model:
	python3 dev/agent-eval/bugfix/run.py --all

# EM1 前置：fixture 的父提交红 / HEAD 绿 / 答案正确性检查（不发模型请求）。
agent-eval-preflight:
	python3 dev/agent-eval/bugfix/run.py --preflight --all

# EM1 nightly：固定 fixture 集走真实模型；document 六个 fixture 仍手动跑。
agent-eval-model-nightly:
	dev/agent-eval/bugfix/nightly.sh

# IMG-05：无编辑器桥时 image 工具必须真的能调用（手动探针，不进 make test）。
headless-image-tools:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-headless-image-tools.lisp

# R 线（归档 batch3）：profile 注册 / 视图与 buffer 解析 / 视图样式钩子 / 回退链（手动探针）。
font-scopes:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-font-scopes.lisp

# LD1.0/1.6：指标、画像、覆盖率、截图 diff（都按需，不是门禁）。
metrics:
	EIKONAL_METRICS_COMMIT=$$(git rev-parse --short HEAD) \
	EIKONAL_METRICS_HOST=$$(hostname) \
	EIKONAL_METRICS_OUT=dev/metrics/latest.sexp \
		sbcl --non-interactive --disable-debugger --load dev/metrics/measure.lisp

metrics-compare:
	sbcl --non-interactive --disable-debugger --load dev/metrics/compare.lisp

polish:
	sbcl --non-interactive --disable-debugger --load dev/metrics/polish.lisp

profile:
	FORM="$(FORM)" MODE="$(or $(MODE),cpu)" \
		sbcl --non-interactive --disable-debugger --load dev/metrics/profile.lisp

cover:
	sbcl --non-interactive --disable-debugger --load dev/metrics/cover.lisp

snap-diff:
	python3 dev/metrics/snap-diff.py "$(BEFORE)" "$(AFTER)" $(SNAP_ARGS)

# T0：固定视觉场景。不是门禁；visuals-diff 逐图调用 snap-diff，默认容差 0.1%。
SNAP_ARGS ?= --tolerance 2 --max-ratio 0.001
visuals:
	./dev/repro-shot -o dev/snapshots/current

visuals-diff:
	@test -n "$(BEFORE)" -a -n "$(AFTER)" || { echo "用法：make visuals-diff BEFORE=<dir> AFTER=<dir>" >&2; exit 2; }
	@rc=0; for f in "$(BEFORE)"/*.png; do \
	  b=$$(basename "$$f"); \
	  python3 dev/metrics/snap-diff.py "$$f" "$(AFTER)/$$b" $(SNAP_ARGS) || rc=1; \
	done; exit $$rc

# 显式更新基线；打印 git 状态，绝不自动在提交/CI 里跑。
visuals-baseline:
	@test -d dev/snapshots/current || { echo "先跑 make visuals" >&2; exit 2; }
	mkdir -p dev/snapshots/baseline
	cp -a dev/snapshots/current/. dev/snapshots/baseline/
	@echo "=== baseline 已更新（人工确认后提交）"; git status --short dev/snapshots/baseline

# T5：60-90s 视觉安全带（不是门禁；差异只报告）。
visual-belt:
	./dev/visual-belt.sh

# 六个运行时包的统一测试入口（手动探针，不是核心回归测试）：逐个跑 make test。
packages:
	dev/probes/check-package-repos.sh

# 可选：offscreen frame 的开/编辑/撤销/存盘冒烟（需要 CLIM，秒级）。
smoke:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/smoke.lisp

# GP1.1：移动/新增 GUI 文件后查漏 import（手动报告，不是门禁）。
# 默认查 surface 包；换包：make import-audit FILE=x.lisp PACKAGE=eikonal.editor.chat
import-audit:
	@test -n "$(FILE)" || { echo "用法：make import-audit FILE=文件.lisp [PACKAGE=包]" >&2; exit 2; }
	sbcl --non-interactive --disable-debugger \
		--load dev/tools/surface-import-audit.lisp -- $(FILE) $(or $(PACKAGE),eikonal.editor.surface)

# EX5：输出层（code/export/）的按需测试与示例。不是默认门禁。
test-export:
	sbcl --non-interactive --disable-debugger --load dev/bootstrap.lisp \
		--eval '(handler-bind ((warning (function muffle-warning))) (asdf:test-system "eikonal.export"))'

test-export-latex:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/bootstrap.lisp \
		--eval '(handler-bind ((warning (function muffle-warning))) (asdf:test-system "eikonal.export/latex/tests"))'

export-goldens:
	sbcl --non-interactive --disable-debugger --load code/export/tests/generate-goldens.lisp

export-example:
	sbcl --non-interactive --disable-debugger --load code/export/examples/export-sample.lisp

# F3：包自动加载三档的启动预算（每档一个独立进程，热 fasl）。
# 数字只算 PACKAGE-STARTUP 段；不是门禁。
startup-budget:
	@root=$$(cd .. && pwd); \
	for mode in none selected all; do \
	  printf '== %s\n' "$$mode"; \
	  env EIKONAL_DIRECTORY="$$root" EIKONAL_PACKAGE_PATH="$$root" \
	      EIKONAL_PACKAGE_AUTO_LOAD="$$mode" \
	      sbcl --non-interactive --load dev/probes/measure-package-startup.lisp || exit $$?; \
	done

# B1：全局 Stop 的两条 eval 路径（child 进程 / worker 线程）各测一次。
stop-paths:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-stop-all.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-stop-worker-eval.lisp

# G4：headless 红队（坏页面/坏输入），不是门禁。
red-team:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-red-team.lisp

# 界面 chrome 的小图标：尺寸够大、三处 chrome 用同一个数、线稿不越界不糊
# （用户 2026-12-05：「info 栏的 emoji 有点小」「编辑面板 info 栏的 emoji 似乎显示错误」）。
chrome-icons:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-chrome-icons.lisp

# B5：restart-last-turn 的选择逻辑（离屏，不真发模型请求）。
restart-turn:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-restart-turn.lisp

# B5.4：杀回合线程的离屏演练（frame 存活 + repair）。
supervisor-drill:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-supervisor-drill.lisp

# B5.2：Stop 宽限期后的 supervisor（记录 + dump，不强杀）。
stop-supervisor:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-stop-supervisor.lisp

# B5.3：running 但没有活线程的会话（发现 + 显式复位）。
stale-turns:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-stale-turns.lisp

# B5.1：回合线程只读清单（探针）。
turn-threads:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-turn-threads.lisp

# B5：线程/进程创建点清单（报告，不是门禁）。
thread-sites:
	python3 dev/probes/check-thread-sites.py

# B6：回合源码快照 + 回滚（文件级首片）。
source-checkpoint:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-source-checkpoint.lisp

# B6：回滚后刷新打开的缓冲区（离屏）。
source-checkpoint-buffer:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-source-checkpoint-buffer.lisp

# B6：回合前未保存 buffer 文本的回滚（离屏）。
source-checkpoint-buffer-unsaved:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-source-checkpoint-buffer-unsaved.lisp

# B6：包安装/配置的回合快照与回滚。
package-checkpoint:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-package-checkpoint.lisp

# SE1：自修改边界/审计/pending-restart/能力目录/扩展事务/定义回滚（手动探针）。
self-modification:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-self-modification.lisp
	./dev/probes/check-self-supervisor.sh

# SE1：在外部 supervisor 下启动/重启应用（手工入口，不是门禁）。
supervise:
	./dev/self-supervisor.sh -- ./run.sh

# 重启生命周期：ready 握手、TERM 落盘、续验选择、默认 supervisor 接线（手动探针）。
restart-lifecycle:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-restart-lifecycle-state.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-restart-continuation.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-restart-resume.lisp
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger --load dev/probes/check-restart-shutdown.lisp
	./dev/probes/check-self-supervisor.sh
	./dev/probes/check-run-supervise.sh

# B7：授权闸拆分（runtime/source 分开；符号闸删除）。
permissions:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-permissions.lisp

# D5：焦点/可见性直接写点的静态审计（报告，不是门禁）。
focus-writes:
	python3 dev/probes/check-focus-writes.py --list

# D5 P4：焦点写点棘轮（只降不升）；改少了用 --update 重写基线。
focus-writes-check:
	python3 dev/probes/check-focus-writes.py --strict

# FM1.6 前置：PORT-KEYBOARD-INPUT-FOCUS 直接写点清单/棘轮（只降不升）。
focus-port-writes:
	python3 dev/probes/check-focus-port-writes.py --list

focus-port-writes-check:
	python3 dev/probes/check-focus-port-writes.py --strict

# FM1.6 前置：current-window/present-window 二次推导清单/棘轮（只降不升）。
focus-rederive:
	python3 dev/probes/check-focus-rederive.py --list

focus-rederive-check:
	python3 dev/probes/check-focus-rederive.py --strict

# FM1.5：view-state-caret / edit:point 直写清单/棘轮（只降不升）。
cursor-writes:
	python3 dev/probes/check-cursor-writes.py --list

cursor-writes-check:
	python3 dev/probes/check-cursor-writes.py --strict

# FM1.6 验收组：纯层 + 真实离屏 transition + caret/IME 探针。
focus-acceptance:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-protocol.lisp
	# FM2：manager / history / 子环境 / 影子 / pane / modal / document navigable
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-manager.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-history.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-environment.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-shadow.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-pane-manager.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-modal-manager.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-binding.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-document-navigable.lisp
	# DC1：document cursor 纯层单位矩阵 / focus parity / fuzz + 1MB 性能
	sbcl --non-interactive --disable-debugger --load dev/probes/check-document-cursor-units.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-document-cursor-parity.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-document-motion-fuzz.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-unification.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-transition.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-question-focus.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-ask-pane.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-isearch-focus.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-isearch-history-focus.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-mx-focus.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-dormant-caret.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-resize-caret.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-external-document-map.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-caret-point.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-caret-records.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-caret-escape.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-caret-spelling.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-caret-cell-involution.lisp
	sbcl --non-interactive --disable-debugger --load dev/probes/check-multi-frame-focus.lisp
	python3 dev/probes/check-cursor-writes.py --strict
	python3 dev/probes/check-focus-port-writes.py --strict
	python3 dev/probes/check-focus-rederive.py --strict

# D8/D9：5MB 文本打开路径基准（headless；断言每一步 <2s）。
open-latency:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-open-latency.lisp

# G4：离屏活 frame 红队（坏页面/5MB 文本/正常编辑），不是门禁。
red-team-live:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-red-team-live.lisp

# D8：200k 行文档的键入延迟基准（headless，不是门禁）。
typing-latency:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-typing-latency.lisp

# O0/O1：40MB 中文 flat 页的中段键入 + 重排延迟基准（headless，不是门禁）。
large-edit-latency:
	sbcl --dynamic-space-size 1024 --non-interactive --disable-debugger \
		--load dev/bench/eikon-large-edit-latency.lisp

# G7/E3：API 分层/导出的唯一数字出口（不是门禁）。
api-only:
	./dev/probes/check-api-only.py

# 运行 context provider 检查（手动探针，不是门禁）。
context-providers:
	sbcl --noinform --non-interactive --load dev/checks/check-context-providers.lisp

# G3：真实语料 smoke（headless）：20 个 knowledge .eikon + 五个同级包与 core eikonal 各一页。
# 不是门禁：真实文件能过页面/模式读取、没变成 placeholder。
real-corpus:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-real-corpus.lisp

# A6：离屏 frame 打开 20 个 knowledge 页面（模式读取 + tree session，不是用眼验收）。
wiki-frame:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-wiki-pages-frame.lisp

# N5：离屏 frame 打开 backlinks 面板（有入链/没有入链两种，不是用眼验收）。
wiki-backlinks-frame:
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-wiki-backlinks-frame.lisp

# F4：离屏 soak（50 个缓冲区、连续编辑；默认 120s）。
# 季度/发布前用 EIKONAL_SOAK_SECONDS=1800 跑长版；不是门禁。
soak:
	EIKONAL_SOAK_SECONDS=$${EIKONAL_SOAK_SECONDS:-120} \
		sbcl --non-interactive --disable-debugger --load dev/probes/check-soak.lisp

# SM1：smex 并入 core 后的手动审计（不是门禁）。core 部分不开窗；provider 部分
# 用 offscreen frame 走真实 M-x。
smex-test:
	sbcl --non-interactive --disable-debugger --load dev/probes/check-smex-core.lisp
	SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
		--load dev/probes/check-smex-provider.lisp

# 纯层断言（解析/路径/层/截断 + 本 checkout 的抽查），不是日常门禁。
project-test:
	sbcl --non-interactive --disable-debugger \
		--load dev/bootstrap.lisp \
		--eval '(asdf:load-system "eikonal.project")' \
		--eval '(asdf:test-system "eikonal.project")'

# ASDF users can also run: (asdf:test-system "eikonal.typesetting").
typesetting-test:
	sbcl --non-interactive \
		--eval '(load "dev/bootstrap.lisp")' \
		--eval '(asdf:test-system "eikonal.typesetting")'

# Build the four-package archive against this checkout and install it in a
# throwaway Quicklisp prefix (dev/build-package-archive.sh).
archive:
	./dev/build-package-archive.sh

clean:
	rm -rf _eikonal-fasl/user-cache
