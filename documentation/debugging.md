# 调试与打磨

> 状态：current；最后核对：2026-12-21。本文是**人 + AI 共用协议**：失败现场怎么读、bug
> 怎么复现、补丁怎么重试、打磨怎么度量。验证口径见 no-gates.md；任务窗口规则见
> `tasks/bugs/README.md`。相关：`dev/repro/`、`dev/metrics/`、`dev/repl.sh`、
> `lisp-inspect` 的 `debug-report` / `methods` / `state` op（agent 工具）。

## 1. 一句话

把工作单位从“文件/函数”换成“**条件 + 场景 + 状态差**”：condition 是数据，restart 是
恢复协议，image 是工作台，macro 只做场景 DSL。目标是在秒级循环里复现、定位、补丁、
重试。**探针不是关卡**：`make test` / `make smoke` 只回答已知问题；红了就修、记账、或删
掉那条探针。

## 2. 四个协议

- **Condition 是数据**：`condition->plist` 转成 `(:class "…" :message "…" :slots (...))`；
  `:message` 给人看，槽给 AI 读。新增条件尽量带 `document` / `position` / `revision` /
  `operation` / `expected` / `actual`；`debug-report` 的 `:condition` 就是这份 plist。
- **Restart 是恢复协议**：

| restart | 语义 |
| :--- | :--- |
| `:retry` | 补丁后重跑整条命令；开新事务，不二次提交旧事务 |
| `:continue` | 带一个值继续，结果 `:ok` |
| `:skip` | 跳过，结果 `:cancelled`（`COMMAND_SKIPPED`） |
| `:abort` | 取消，结果 `:cancelled`（`COMMAND_ABORTED`） |

`COMMAND-OUTCOME` 只收关键字名；`execute-command :recovery NAME` 用同名。agent 先读
`:recoveries`，补丁后再带同名重调；人侧默认不打断输入，`M-x lisp-command-restart-toggle`
打开迷你缓冲 restart 选择。

- **Image 是工作台**：改函数体/方法用 `./dev/repl.sh --compile FILE` → `--load FILE` →
  重跑场景；改宏/类/槽/包/`.asd`/加载顺序要重启（MOP 迁移只用于非核心数据）。镜像里改过
  的定义必须在同一会话同步回源码，`--history` 是复核证据；不允许“只在 image 里存在”的
  定义进入验收。
- **Macro 只用在场景层**：核心用函数和泛型（可 trace/describe/重定义）；
  `dev/repro/scenario.lisp` 是唯一场景 DSL。

## 3. `debug-report`

- 取法：人读失败消息；agent 用 `lisp-inspect {op:"debug-report"}`；平台查询 `(:debug-report)`；Lisp
  `(eikonal.editor.base:debug-report :condition c :frame f)`。普通路径**不组装**报告，只在
  失败/debug 时收集，默认 <8KB。
- Schema（format 1）：`:format`、`:time`、`:condition`、`:restarts`、`:backtrace`（<=20）、
  `:command`、`:input`（<=20）、`:document`（class/revision/edit-epoch/nodes/undo-depth/
  redo-depth/annotations）、`:noted-errors`（count/last/前 8 个 site）、`:evals`（<=10）、
  超限时 `:truncated`。`:TEXT` 是给人看的短视图（同 `debug-report-text`）；plist 给 AI。
- `:NOTED-ERRORS` 是被 `WITH-NOTED-ERRORS` 降级的失败，所以「界面看起来没事、其实某处一直
  在吞错」也能看到。超 8KB 按 `evals → input → noted-errors → backtrace 减半 → message
  截断` 收缩。在 `handler-bind` 里调用时 `:condition` 活着、`:restarts` 可调用；事后调用
  仍能拿到 condition 副本、restart 名、`COMMAND-OUTCOME-BACKTRACE`、输入环与 document 状态。

## 4. 修 bug 循环

1. **留红**：在 `dev/repro/<日期>-<短名>.lisp` 写最小场景，先跑确认红。例：
   `(with-editor-scenario (:name "…") (insert "abc") (undo) (assert-document-text "abc")
   (assert-undo-depth 0))`。
2. **看现场**：跑 `lisp-inspect {op:"debug-report"}`，读 condition / restarts / document revision / 最近
   输入。
3. **活补丁**：`./dev/repl.sh --compile` → `--load`；或改源码后 `run.sh` 重启。
4. **重试**：agent 带 `:recovery :retry` 重调同一条命令；人用 `M-x` 重跑。
5. **转绿**：场景通过，`make repro FILE=<名字>` 单独复核；能收敛成长期断言的加进
   `dev/checks/` 最接近的一条，不为一个 bug 新建门禁。
6. **提交**：写清修前症状、场景名、修后数字。

### UI / 启动 / 重绘类

- **按用户说的状态复现**：用户说「重启之后」就在冷启动窗口复现；说「打字时」先
  `editor {op:"state"}`，再用 `editor-act {op:"input"}` 推真实按键；热装载 image 不是
  冷启动状态。
- **证据分三级**：L1 离屏探针、L2 热装载活窗、L3 冷启动活窗 + 真实按键 + 截图。启动/
  布局/重绘类只认 L3；只有 L1 就写「未在真实窗口验证」。探针须父提交（或 `OLD_*` 旧
  路径）红、新代码绿。
- **临时产物放 `/tmp`**：截图、探针日志、临时 state 放 `<临时目录>/eikonal/`，诊断日志放
  `.../logs/`（`$TMPDIR` 有值时跟它走）；持久缓存（autosave）在
  `$XDG_CACHE_HOME/eikonal/`。`~/.eikonal.d/` 只放配置、会话、票、主题、包、持久缓存与
  跨重启的 source-checkpoint / eval 会话状态。
- **两次假设不中就停手**：先打点找最后落笔者，或用 `editor {op:"records"}` 看记录层。
- **重绘问题优先收所有权**：一个区域只有一个所有者；补钩子的改动要在提交信息里写清为什么
  不能收所有权。
- **先钉场景，再过证据门**：`editor {op:"scene"}` 给 image mode/hot、window、focus、pane
  rects、composer ring/region；`editor {op:"finish"}` 要求 level / 复现 / 修前 / 修后 /
  父提交红 / HEAD 绿 / 截图，缺项 `NOT ACCEPTED`；`editor {op:"verify"}` 变成
  fresh-context verifier prompt，`editor-act {op:"verify-run"}` spawn 只读子代理并等
  `VERDICT: PASS|FAIL`；无法复核的写 `CANNOT_CHECK`。
- **verifier 能自己造「父提交红」**：`lisp-inspect {op:"git", query:"diff"}` 只读 git
  （写操作 `GIT_OP_REFUSED`，不走 shell）；`run-probe {rev:"<parent>"}` 建 detached
  worktree、拷当前探针、离屏跑并在结束/失败/超时 cleanup。verifier 仍是同一模型的 fresh
  context。

## 5. 场景 DSL

`dev/repro/scenario.lisp`（`eikonal.repro` 包）：

```lisp
(with-editor-scenario (:name "…" :text "初始正文") …)
(insert "…") (delete [N]) (undo) (redo) (goto index offset)
(select start-index start-offset end-index end-offset)
(call-command name &rest args)               ; 有 frame 时走 execute-command
(assert-document-text "…") (assert-node-count N)
(assert-undo-depth N) (assert-no-condition form…)
(snapshot "name") (compare-snapshot "name")
```

无窗口、无锁、in-process；失败信号 `SCENARIO-FAILURE`，runner 打
`@@@ 失败 [file] check` 并非零退出。`make repro FILE=名字` 跑一个；`make repro-all` 跑
全部。早期独立脚本 `edit-context.lisp` / `transaction-nesting.lisp` 不进 runner。场景不是
门禁：`make test` 不跑它们。

## 6. strict 模式

`./run.sh --strict`（= `EIKONAL_STRICT=1`）：`*EIKONAL-STRICT*` 每次成功 session-edit 后
跑 `check-document-invariants` + 行索引检查；`*STRICT-DOCUMENT-TRANSACTIONS*` 要求
`document-insert/-delete/-replace` 在事务内；`with-noted-errors` 不再静默吞错，给
`:continue` / `:abort`；命令失败时 `command-outcome` 附 `:debug-report`。默认全关，只用于
可疑编辑/场景，不是生产档。

## 7. 打磨判据

指标：startup（warm/cold）、p95 按键、整页刷新、alloc/按键、GC 次数、场景运行时间、
`debug-report` 大小、删除行数、像素 diff；`dev/metrics/baseline.sexp` 记日期、commit、
机器。**只接受“至少一项改善，且没有 >10% 回归”的 polish**，before/after 都要有数字。

```sh
make metrics              # 写 dev/metrics/latest.sexp
make metrics-compare      # 与 baseline 比，>10% 回归非零退出
make polish               # 写 dev/metrics/polish.sexp（before/after）
make profile FORM='(…)'   # sb-sprof CPU/alloc，top N
make cover                # sb-cover HTML（dev/metrics/cover/）
make snap-diff BEFORE=… AFTER=…   # 像素 diff（容差/区域）
```

## 8. 已知边界

方法查询：`lisp-inspect {op:"methods", name:"...", class:"..."}` 或
`specializers:["类名", ...]` 按类继承关系回答 **class-compatible 候选**
（`:yes` / `:no` / `:unknown`），同时给出泛型的 lambda list、文档和方法组合；它不是
CLOS exact dispatch，eql 特化器只能报 `:unknown`。多参数泛型不需要回 REPL 自己问。
扩展面的泛型目录在 `lisp-inspect {op:"extension-points"}` 的 `:protocols` 段，先用目录
定位协议，再用 `methods` 查具体方法。

`debug-report` 的 backtrace 是 SBCL debug info（其他 Lisp 给 NIL 并保留文本）；
`dev/repro/` 的 headless 场景不覆盖 accept / 键位 / 鼠标，这些仍靠 `make smoke` 或真实
窗口；strict 只由 `--strict` / `EIKONAL_STRICT=1` 打开；不新增门禁、不写通用测试框架、
不在生产路径常开 instrumentation。
