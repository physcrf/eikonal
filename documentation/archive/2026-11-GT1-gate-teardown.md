# GT1 · 门禁拆除与验证下沉

> 状态：completed（2026-11-30 归档）；最后核对：2026-11-30。结果见 §8。
> 来源：用户判断门禁系统“之前表现不好”，决定不再把它作为验收口径；要求
> “给系统减负”。结论是：拆门禁编排，保留核心断言，验证下沉到活镜像。

## 0. 一句话

拆掉 `dev/check-all.sh` 这套批处理门禁的编排、策略、报告、锁与棘轮；保留
4 条抓数据完整性的核心断言，改成 in-process 的 `make test`；验证下沉到
`make test` / `dev/repl.sh` / `dev/repro/`。**拆的是门禁，不是断言；删的是流程，
不是设计文档。**

## 1. 背景与判断

- **门禁不在运行时。** `eikonal.test.asd` 只有 `asdf:test-system` 才加载，
  正常 `run.sh` 不碰；`dev/` 下的脚本更不会进镜像。删门禁不会让启动快 1ms、
  内存少 1MB。要减运行时负担，看 7.5s 启动、包加载与布局缓存，不是门禁。
- **门禁的体量。** `dev/check-all.sh` 981 行；`dev/audits` 71 个 `check-*.lisp`、
  12,213 行（占 `dev/` Lisp 的 79%）；`tools/` 13 个 Python 脚本、2,483 行；
  20+ 个文档引用；每次 30–60 秒、一把全局锁、一堆 `gate-report*`、一个 56MB 的
  `dev/.gate.log`。
- **表现不好通常不是“检查不够”，是“形态不对”。** fresh-process 的批处理审计，
  对一个靠 image/REPL/真实窗口活着的 Lisp 系统，慢、隔、易 flake；绿了不代表对，
  红了也不代表坏，最后必然被绕过。
- **但断言不能一起删。** `document-model` / `document-transaction` /
  `document-paths` / `api-surface` 这 4 条抓的是数据损坏与契约断裂，是硬知识；
  全删光等于把 55 万行唯一的自动安全网删掉。接受 best-effort 也可以，但要明说。

## 2. 范围

**做：**

- 删门禁编排、提交策略、报告、锁、quick/full/workspace scope、红棘轮。
- 保留 4 条核心断言，做成 in-process `make test`（无锁、无 fresh-process 编排）。
- 把验证下沉到 `make test`、可选 `make smoke`、`dev/repl.sh`、`dev/repro/`。
- 更新所有引用门禁的文档与 ASDF `test-op`。
- 补运行时断言（事务栈/位置/跨 document 挂起），作为删门禁的补偿。

**不做：**

- 不改 `code/document` 的协议语义；不删 design 文档（`architecture.md`、
  `document-model.md`、`rendering-roadmap.md`）。
- 不删 `dev/repl.sh`、`dev/bootstrap.lisp`、`dev/make-core.lisp`、`dev/startup-matrix.sh`。
- 不把测试重新做成另一套门禁（不加锁、不加报告、不加 fresh-process 编排）。
- 不追求 151 条覆盖；只保留能抓数据损坏的 4 条 + 新增运行时断言。

**窗口建议：** GT1.1–GT1.4 放在一个窗口（策略、移植、删编排必须一起完成，否则中间
状态跑不起来）；GT1.5–GT1.6 可同窗口或下一窗口；GT1.7 可拆 GT2。

## 3. 目标状态

```sh
make test        # 5–10s，in-process：document/typesetting + 4 条核心不变量
make smoke       # 可选：offscreen frame 开/编辑/撤销/存
make style       # 可选：只报告，不阻断
make docs        # 可选：只查文档链接与退役术语
dev/repl.sh      # 真正的回路
dev/repro/*.lisp # 每个 bug 的最小复现
```

没有 `check-all.sh`、没有 `gate-status.sh`、没有 `gate-report*`、没有
`quick/full/workspace`、没有 `.eikonal-gate.lock`。

## 4. 实施步骤

### GT1.1 策略先行（先改文档，不改脚本）

- `AGENTS.md`：删 §0 的“门禁绿了再提交”、`check-all.sh` 用法、锁、scope 表；
  改为“`make test` + 真窗口试用”。
- `README.md`：`make check` 段改为 `make test`；删 `--full/--workspace` 说明。
- `documentation/tasks/README.md` §1.1：“agent 门禁绿后直接提交”同步改。
- 验收：`grep -rn "check-all\|audit-weekly\|门禁绿" AGENTS.md README.md` 只剩
  历史/归档引用。

### GT1.2 移植 4 条核心断言

- 保留：`dev/audits/check-document-model.lisp`（235 checks）、
  `check-document-transaction.lisp`（63）、`check-document-paths.lisp`（44）、
  `check-api-surface.lisp`（35）。
- 形式：`dev/checks/*.lisp` + `dev/checks/run.lisp`（约 20 行 runner），或并进
  `code/document/test/` 的 fiveam；优先选改动小、失败信息清楚的那个。
- `make test` 同时跑 `eikonal.document/tests` 与 `eikonal.typesetting/tests`；
  目标 <10s，无锁，可重复。
- 验收：`make test` 绿；单独跑每个 check 文件也能绿；失败信息带文件/检查名。

### GT1.3 归档/删除其余 67 个 audit

- 删除 `dev/audits/check-*.lisp` 中不在 4 条名单里的；`git rm`，不要 `git add -A`。
- 手动探针（如 `check-clim-capabilities.lisp`）移到 `dev/probes/`，不留在
  `dev/audits/`；它们不是回归测试，是排查工具。
- 在结果里列出删除清单（文件名 + 行数），方便 `git log` 找回。
- 验收：`dev/audits/` 只剩 4 个（或整目录删除）。

### GT1.4 删编排与接线

- 删：`dev/check-all.sh`、`dev/gate-status.sh`、`dev/audits/quick-core.txt`、
  `dev/gate-report*.sexp`、`dev/.gate.log`、`dev/check-workspace.lisp`。
- 手动工具移到 `dev/probes/`：`dev/check-structure.lisp`、
  `dev/check-package-archive.lisp`、`dev/check-package-repos.sh`、
  `dev/mutation-check.sh`；它们不是回归测试，按需跑。
- `Makefile`：删 `check`、`check-quick`、`audit`、`audit-weekly`、`audit-only`、
  `gate-status`、`workspace`、`test-full`、`size`、`swallowing`、
  `package-boundary`、`package-boundary-update` 等目标；保留/新增 `test`、
  `test-fast`、`smoke`（可选）、`style`（可选）、`docs`（可选）。
- `code/test/eikonal.test.asd`：不再 `run-program bash check-all.sh`；改成依赖
  `eikonal.document/tests` + `eikonal.typesetting/tests` + 4 条 checks。
- `code/gui/clim-esa/eikonal.editor.asd` 的 `:in-order-to ((test-op ...))` 指向新
  test system。
- 验收：`asdf:test-system "eikonal.editor"` 不再调 bash；`make test` 绿。

### GT1.5 删红棘轮

- 删 `tools/check-file-size.py` + `tools/file-size-allowlist.txt`、
  `tools/package-boundary.py` + `tools/package-boundary-baseline.txt`、
  `tools/check-error-swallowing.py` + `tools/error-swallowing-allowlist.txt`；
  或整体移到 `tools/optional/`，默认不跑。
- `check-style.py` 保留为 `make style` 的可选 linter；不进任何自动流程。
- `check-doc-links.py` 保留为 `make docs` 的可选检查——文档是 AI 的跨会话记忆，
  坏链接比坏测试更贵。
- 验收：`grep -rn "file-size\|package-boundary\|error-swallowing" Makefile dev/`
  为空。

### GT1.6 文档收口

- 更新：`documentation/status.md` §1（验证方式）、`COMPATIBILITY.md`（gate scope 表）、
  `dev/README.md`、`dev/audits/README.md`（改成归档说明）、`documentation/README.md`
  （任务与验证、索引）、`README.md`、`AGENTS.md`。
- 删/改 20+ 处引用；跑 `python3 tools/check-doc-links.py` 确认无死链。
- 验收：`grep -rn "check-all\|audit-weekly\|gate-report\|quick-core" --include='*.md' .`
  只剩 `archive/` 与 `CHANGELOG.md` 的历史记录。

### GT1.7 运行时断言（补偿；可拆 GT2）

- `document-insert`/`document-delete`/`document-replace` 入口：`check-type` +
  `assert` 文档身份、位置边界、事务打开；错误消息带 document、revision、事务栈。
- dev 模式：`*document-transaction*` 带一个栈；检查重入、跨线程、跨 document
  挂起；违反时 `cerror` 给 `abort`/`continue`。
- `dev/repro/` + `dev/repro/README.md`：每个 bug 一个最小脚本；修完留档。
- 验收：故意在事务外调用 `document-insert`，报错含调用点与 document；故意跨线程
  开事务，`cerror` 可 abort/continue。

### GT1.8 验收

- `make test` 绿（<10s）；`EIKONAL_RUN=0 ./run.sh` 构建；真窗口开/编辑/撤销/存。
- `git status` 只含本任务文件；结果节写清删除/保留/新命令/遗留。

## 5. 保留 / 删除 / 归档清单

| 对象 | 处置 | 理由 |
| --- | --- | --- |
| `dev/repl.sh`、`dev/bootstrap.lisp`、`dev/make-core.lisp`、`dev/startup-matrix.sh` | 保留 | 活镜像回路，门禁之外的核心资产 |
| `dev/audits/check-document-model/transaction/paths/api-surface` | 保留并改名/移植 | 数据完整性断言 |
| `dev/audits` 其余 67 个 `check-*.lisp` | 删除（git 历史保留） | 手动/历史审计，维护成本 > 收益 |
| `dev/check-all.sh`、`gate-status.sh`、`quick-core.txt`、`gate-report*`、`.gate.log` | 删除 | 门禁编排与产物 |
| `dev/check-workspace.lisp`、`check-structure.lisp`、`check-package-archive.lisp`、`check-package-repos.sh`、`mutation-check.sh` | 删除或移到 `dev/probes/` | 跨仓/结构/变异检查，非日常 |
| `tools/check-file-size.py`、`package-boundary.py`、`check-error-swallowing.py` + allowlist | 删除 | 红棘轮，已不是 ratchet |
| `tools/check-style.py`、`check-doc-links.py` | 保留为可选 linter | 新代码格式与文档链接仍有价值 |
| `Makefile` 门禁目标 | 删除 | 由 `make test`/`make style`/`make docs` 取代 |
| `code/test/eikonal.test.asd` 的 bash shell-out | 删除并重写 | `asdf:test-system` 应跑 Lisp，不应 shell 出去 |
| design 文档（architecture/document-model/rendering-roadmap） | 保留 | 不是门禁，是系统记忆 |

## 6. 验收判据

- `test ! -e dev/check-all.sh`；`grep -rn "check-all\|audit-weekly\|gate-report"` 在
  当前文档/脚本里为空（历史文档除外）。
- `make test` 在干净 fasl 下 <10s 绿；`asdf:test-system "eikonal.editor"` 不调 bash。
- `dev/audits/` 只剩 4 个（或目录删除）；删除清单在结果节。
- `python3 tools/check-doc-links.py` 绿；`EIKONAL_RUN=0 ./run.sh` 构建；真窗口试用通过。
- 结果节记录：删了哪些文件/行数、保留哪 4 条、新命令、遗留（GT1.7 是否拆出）。

## 7. 风险与回退

- **失去唯一自动数据完整性检查** → 4 条断言 + GT1.7 运行时断言；若 4 条也保不住，
  明确接受 best-effort，并在 `status.md` 写清。
- **文档漂移** → GT1.1 先改策略，GT1.6 同批更新；跑 `check-doc-links.py`。
- **agent 继续跑旧命令** → `AGENTS.md`/`README.md` 先改；旧命令从 Makefile 删除，
  让失败立刻可见。
- **ASDF 消费者断** → 保留 `eikonal.test` 系统名，只换实现；不删系统。
- **回退** → 整批 `git revert`；4 条断言与 `dev/repl.sh` 不受影响。

## 8. 结果

**状态：completed（2026-11-30）。** GT1.1–GT1.6 全部落地；GT1.7 只做了运行时断言子集
（严格事务模式、事务栈、错误报告），跨线程 `cerror` 拆 GT2；GT1.8 验收通过。

### 8.1 改了什么

- 保留 4 条核心断言，迁到 `dev/checks/`：
  - `check-document-model.lisp`（235）、`check-document-transaction.lisp`（63）、
    `check-document-paths.lisp`（44）、`check-api-surface.lisp`（35），合计 377；
  - `support.lisp`（`check`/`report-audit`，无失败 dump/看门狗）、`run.lisp`
    （计时与退出码）、`api-surface.sexp`（稳定面基线）。
- 新增 ASDF 系统：`eikonal.checks`（4 条检查）与 `eikonal.test`（纯层 28 + 185 +
  4 条检查）。`eikonal.test` 先跑纯层再加载 editor：typesetting 测试里的
  inline-object stub 会被 `eikonal.typesetting.clim` 的同名方法覆盖。
  `asdf:test-system "eikonal.editor"` 指向 `eikonal.checks`，不再 shell 出去调 bash。
- `make test`（热 fasl 约 6s / 冷 fasl 首次约 10s）成为唯一日常入口；
  `make test-fast` 保留；新增可选 `make smoke`（offscreen 开/编辑/撤销/存盘 5 项）；
  `make docs` / `make style` 只报告不阻断。
- `Makefile` 删 12 个门禁/棘轮目标（check、check-quick、audit、audit-weekly、
  audit-only、gate-status、workspace、test-full、size、swallowing、
  package-boundary、package-boundary-update）；`release-check` 改为
  `release-facts + test + archive`。
- 删：`dev/check-all.sh`（981 行）、`dev/gate-status.sh`（55）、
  `dev/check-workspace.lisp`（66）、`dev/tools/nightly-gate.py`（237）、
  `dev/tools/repro-flaky.sh`（89）、`dev/tools/install-nightly.sh`（146）、
  `dev/mutation-check.sh` 与变异工具，以及 gate-report / `.gate.log` / 锁。
- 删 `dev/audits/` 其余 67 个 `check-*.lisp`（`dev/audits/*.lisp` 12,893 行 →
  `dev/checks/` 4 条 2,752 行 + support/run 77 行）；`check-clim-capabilities`、
  `probe-viewport`、`runtime-recovery-*`、`check-structure`、`check-package-archive`、
  `check-package-repos` 移到 `dev/probes/`。
- 删三个红棘轮：`tools/check-file-size.py`（168）+ allowlist、
  `tools/package-boundary.py`（157）+ baseline、`tools/check-error-swallowing.py`
  （183）+ allowlist。`check-style.py` / `check-doc-links.py` /
  `check-retired-terms.py` 保留为手动目标。
- GT1.7 子集：`*strict-document-transactions*`（dev 模式；事务外编辑报
  `document-edit-outside-transaction`，报告带 document / revision / 调用点）、
  `*document-transaction-stack*` 与 `document-transaction-depth`；跨 document 错误
  报告带事务栈深。`dev/repro/edit-context.lisp`（8 项）与
  `dev/repro/transaction-nesting.lisp`（10 项）固定这些契约。
- 文档：`AGENTS.md`、`README.md`、`COMPATIBILITY.md`、`dev/README.md`、
  `dev/bootstrap.md`、`documentation/status.md` §1/§3.4、`extending.md`、
  `mode-system.md`、`autosave.md`、`trial.md`、`document-model.md`、
  `document-contract.md`、`api-stability.md`、`chat.md`、`package-index.md`、
  `package-system.md`、`rendering-roadmap.md`、`documentation/README.md`、
  `documentation/tasks/README.md` 同步收口。

### 8.2 跑过的命令

- `make test`：377 条核心检查 + `eikonal.document/tests` 28 +
  `eikonal.typesetting/tests` 185，0 失败；热 fasl 约 6.0s，冷 fasl 首次约 10.1s。
- 单跑 4 条：`sbcl --non-interactive --load dev/checks/check-*.lisp` 各自绿。
- `asdf:test-system "eikonal.editor"`：377/377，0 次 bash 调用（5.8s）；
  `asdf:test-system "eikonal.test"`：纯层 + 4 条全绿（5.9s）。
- `make smoke`：5/5（离屏 frame 开、开纯文本、插入、撤销、存回）。
- `dev/repro/edit-context.lisp` 8/8、`dev/repro/transaction-nesting.lisp` 10/10。
- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`（6.8s）。
- `python3 tools/check-doc-links.py`：`@@@ 文档链接与命令一致`；
  `python3 tools/check-retired-terms.py`：`@@@ 退役术语没有以现在时残留`。

### 8.3 遗留

- GT1.7 的跨线程事务 `cerror`（abort/continue）拆 GT2；当前只有事务栈与跨 document
  检查，跨线程行为仍由 document 事务原有的「同线程才能撤销」约束保证。
- `asdf:test-system "eikonal.test"` 在 test-op 里 `asdf:load-system "eikonal.checks"`
  会打一条 ASDF deprecation warning；原因是纯层必须在 editor 之前跑（typesetting 的
  inline-object stub 会被 CLIM 同名方法覆盖），不能用普通 `:depends-on` 表达顺序。
- 历史记录保留旧命令：`documentation/history/`、`documentation/releases/0.8.0.md`、
  `CHANGELOG.md`、`documentation/archive/` 不改写；当前文档已无门禁引用
  （`grep -rn "check-all\|audit-weekly\|gate-report\|quick-core" --include='*.md' .`
  只剩这些历史位置与 gitignored 的本地 `dev/reports/`）。
- 未删 `dev/restore-drill.sh` / `dev/bootstrap-container.sh`，已改为调用 `make smoke`；
  `dev/install-hooks.sh` 与 `tools/commit_rules.py` 的承重路径从 `dev/audits/` 改成
  `dev/checks/`。

### 8.4 阻塞

无。
