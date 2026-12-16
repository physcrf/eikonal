# 调试与打磨（LD1）

> 状态：current；最后核对：2026-12-03。本文是 LD1 的**人 + AI 共用协议**：
> 失败现场怎么读、bug 怎么复现、补丁怎么重试、打磨怎么度量。能力事实仍以
> README.md 为准；本仓不设门禁，验证口径见
> no-gates.md；任务窗口规则见本地 `tasks/bugs/README.md`（工作记忆，不入库）。
> 相关：`dev/repro/`（场景库）、`dev/metrics/`（指标）、`dev/repl.sh`（活镜像）、
> `lisp-debug-report` / `lisp-methods` / `lisp-state`（agent 工具）。

## 1. 一句话

把工作单位从“文件/函数”换成“**条件 + 场景 + 状态差**”：condition 是数据，
restart 是恢复协议，image 是工作台，macro 只做场景 DSL。目标是在秒级循环里
复现、定位、补丁、重试，而不是重启 + 等批处理。

**探针不是关卡。** `make test` / `make smoke` 只回答已知问题；验收靠这里的
秒级循环和真实窗口。红了就修、记账、或删掉那条探针，不要把它藏起来，也不要
把「探针绿」当成「功能对」。

## 2. 四个协议

### 2.1 Condition 是数据

`condition->plist` 把条件转成 plist：

```lisp
(:class "document-boundary-error"
 :message "…"
 :slots (:document #<…> :position #<…>))
```

`:message` 给人看；槽给 AI 读。新增条件尽量带 `document` / `position` /
`revision` / `operation` / `expected` / `actual`。`debug-report` 里的
`:condition` 就是这份 plist。

### 2.2 Restart 是恢复协议

命令边界（`execute-command`）提供：

| restart | 语义 |
| :--- | :--- |
| `:retry` | 补丁后重跑整条命令；开新事务，不二次提交旧事务 |
| `:continue` | 带一个值继续，结果 `:ok` |
| `:skip` | 跳过，结果 `:cancelled`（`COMMAND_SKIPPED`） |
| `:abort` | 取消，结果 `:cancelled`（`COMMAND_ABORTED`） |

`COMMAND-OUTCOME` 只收关键字名；`execute-command :recovery NAME` 用同一个名字。
agent 先读 `:recoveries`，补丁后再带同一个名字重调。人侧默认不打断输入；要交互提示时
`M-x lisp-command-restart-toggle` 打开迷你缓冲 restart 选择。

### 2.3 Image 是工作台

- 改函数体 / 方法：`./dev/repl.sh --compile FILE` 看 warning → `--load FILE` →
  重跑场景；不用重启。
- 改宏 / 类 / 槽 / 包 / `.asd` / 加载顺序：重启（MOP 迁移只用于非核心数据）。
- 镜像里改过的定义必须在同一会话同步回源码；`--history` 是复核证据。
- 不允许“只在 image 里存在”的定义进入验收。

### 2.4 Macro 只用在场景层

核心继续用函数和泛型（可 trace / describe / 重定义）。`dev/repro/scenario.lisp`
是唯一的场景 DSL，目前约 250 行；不写通用测试框架。

## 3. `debug-report`

### 3.1 取法

- 人：`M-x` 后无命令？直接读失败消息；agent：`lisp-debug-report` 工具。
- 平台查询：`(:debug-report)`（frame 局部，走 `platform-query`）。
- Lisp：`(eikonal.editor.base:debug-report :condition c :frame f)`。
- 普通路径**不组装**报告；只有失败/debug 时才收集，默认 <8KB。

### 3.2 Schema（format 1）

```lisp
(:format 1
 :time "2026-11-30T23:30:00+08:00"
 :condition (:class "document-boundary-error" :message "…" :slots (...))
 :restarts ((:name "retry" :keyword t :description "…" :live t) ...)
 :backtrace ((:index 0 :function "…" :source "file" :line NIL :form 3) ...) ; <=20
 :command (:status :failed :command "…" :args (...) :code "…"
           :recoveries (...) :backtrace (...))
 :input ((:type :key :x 10 :y 20 :focus (...) :detail (...)) ...)          ; <=20
 :document (:class "text-buffer" :revision 42 :edit-epoch 43
            :nodes 120 :undo-depth 3 :redo-depth 0 :annotations 8)
 :noted-errors (:count 17 :last (:context "…" :class "…" :message "…")
                :top ((:site "…" :count 9) ...))                          ; <=8 个位置
 :evals ((:time ... :form "…" :status :ok ...) ...)                        ; <=10
 :truncated (:evals :input ...))                                           ; 超限时
```

`:TEXT` 是给人看的短视图（同 `debug-report-text`）；plist 给 AI。
`:NOTED-ERRORS` 是被 `WITH-NOTED-ERRORS` 降级的失败（总次数、最近一条、前 8 个
位置），所以「界面看起来没事、其实某处一直在吞错」也能在报告里看到。
超 8KB 时按 `evals → input → noted-errors → backtrace 减半 → message 截断` 的
顺序收缩，并写 `:truncated`。

### 3.3 现场性

- 在 `handler-bind` 里调用时 `:condition` 活着，`:restarts` 可调用，backtrace 是
  失败点栈。
- 事后调用（命令结果对象）仍能拿到 condition 副本、restart 名（不可再调用）、
  失败栈（`COMMAND-OUTCOME-BACKTRACE`）、输入环与 document 状态。

## 4. 修 bug 循环

1. **留红**：在 `dev/repro/<日期>-<短名>.lisp` 写最小场景，先跑一次确认它红。
   ```lisp
   (with-editor-scenario (:name "undo-after-insert")
     (insert "abc")
     (undo)
     (assert-document-text "abc")
     (assert-undo-depth 0))
   ```
2. **看现场**：失败时跑 `lisp-debug-report`，读 condition / restarts / document
   revision / 最近输入。
3. **活补丁**：`./dev/repl.sh --compile` → `--load`；或改源码后 `run.sh` 重启。
4. **重试**：agent 带 `:recovery :retry` 重调同一条命令；人用 `M-x` 重跑。
5. **转绿**：场景通过，`make repro FILE=<名字>` 单独复核；能收敛成长期断言的再
   加进 `dev/checks/` 最接近的一条，不为一个 bug 新建门禁。
6. **提交**：写清修前症状、场景名、修后数字；`make test` 绿。

### 4.1 UI / 启动 / 重绘类：按报告的状态留红

上面的 1–6 是纯层 bug 的循环；重绘类 bug 的「红」常常只在真实窗口的某个状态里出现
（冷启动、焦点、任务条、滚动位置）。这类 bug 额外守五条：

- **按用户说的状态复现。** 用户说「重启之后」就在冷启动的窗口里复现；说「打字时」
  就先 `editor {op:"state"}`，再用 `editor-act {op:"input"}` 推真实按键。热装载的
  image 不是冷启动的状态，不能替代。
- **证据分三级，写清是哪一级。** L1 = 离屏探针；L2 = 热装载活窗；L3 = 冷启动活窗 +
  真实按键 + 截图。启动 / 布局 / 重绘类的「修好了」只认 L3；只有 L1 就写「未在真实
  窗口验证」。探针必须在父提交（或 `OLD_*` 旧路径）上失败、在新代码上通过；两边都
  绿的是不变量，不是红前绿后。
- **临时测试产物尽量放 `/tmp`，不放用户状态目录。** 截图、探针日志、临时 state 放
  `<临时目录>/eikonal/`（通常 `/tmp/eikonal/`）；`editor-snapshot` 默认
  `/tmp/eikonal/screenshots/`。运行诊断日志（crash log、startup-frame、
  chat-layout-dump、可选的 eval log）放 `<临时目录>/eikonal/logs/`（通常
  `/tmp/eikonal/logs/`），`$TMPDIR` 有值时跟它走。持久缓存（autosave）仍在
  `$XDG_CACHE_HOME/eikonal/`。`~/.eikonal.d/` 只放配置、会话、票、主题、包、持久缓存，
  以及需要跨重启的 source-checkpoint / eval 会话状态。
- **两次假设不中就停手。** 同一症状连续两个修法都不能在报告的状态里让探针红，不要
  再提第三个猜测；先打点找**最后落笔者**（哪层窗格、什么裁剪区、哪个矩形、哪次重绘），
  或者用 `editor {op:"records"}` 看记录层。
- **重绘问题优先收所有权。** 加一个 `:after` / 重绘入口就是把正确性押在落笔顺序上。
  目标是一个区域只有一个所有者（子窗格裁到内轮廓，或固定顺序的合成层）；补钩子的
  改动要在提交信息里写清为什么不能收所有权。
- **先钉场景，再过证据门。** `editor {op:"scene"}` 一次给出 image mode/hot、window、
  focus、pane rects、composer ring/region；`editor {op:"finish"}` 要求 level / 复现 /
  修前 / 修后 / 父提交红 / HEAD 绿 / 截图，缺项直接 `NOT ACCEPTED`；`editor
  {op:"verify"}` 把这些字段变成一段 fresh-context verifier prompt，
  `editor-act {op:"verify-run"}` 直接 spawn 一个带 verifier persona + 严格只读
  tool-filter（不含 `editor-act`）的子代理并等它给 `VERDICT: PASS|FAIL`；live key
  input 是父代理的 L3 证据，verifier 只能把无法复核的项写进 `CANNOT_CHECK`。

### 4.2 verifier 能自己造「父提交红」（VR1）

- `lisp-inspect {op:"git", query:"diff"}` 是只读 git 查询：`show` / `log` / `diff` / `rev-parse` /
  `status` / `ls-tree`，接受 `rev`、`file`、`path`、`limit`；输出有界（默认 400 行、
  上限 1000 行 / 64 KiB）。`checkout`、`commit`、`reset`、`clean`、`stash`、`worktree`、
  `config`、`push` 直接 `GIT_OP_REFUSED`；revision 不能以 `-` 开头，不经过 shell。
  它是 `lisp-inspect` 的 op，所以父代理也能只读调用（没有新增写能力）。
- `run-probe {rev:"<parent>"}`（默认 HEAD）在 `<tmp>/eikonal/verify-worktrees/<sha>/` 建
  detached worktree，把**当前** `dev/probes/<name>.lisp` 拷进去，用
  `EIKONAL_WORKSPACE` 指回真实工作区、`EIKONAL_FASL_DIR` 指到 worktree、离屏
  `EIKONAL_RUN=0` 跑；默认超时 10 分钟，结果带 `built-p` / `elapsed-ms`，结束/失败/
  超时都 `git worktree remove --force` + `prune`。`:cwd` 限制在会话工作区/仓库内。
- verifier 的 prompt/persona 现在明确告诉它这两条路；「父提交红」不再是只能写
  `CANNOT_CHECK` 的项。它仍是同一模型的 fresh context，不是独立第三方；真实按键
  仍是父代理的 L3 证据。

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

- 无窗口、无锁、in-process；失败信号 `SCENARIO-FAILURE`，runner 打
  `@@@ 失败 [file] check` 并非零退出。
- `make repro FILE=名字` 跑一个；`make repro-all` 跑全部。
- `dev/repro/edit-context.lisp` / `transaction-nesting.lisp` 是 GT1 的旧独立脚本
  （自己 quit），不进 runner；新 bug 一律用日期命名并走 DSL。
- 场景不是门禁：`make test` 不跑它们；改动对应模块时手动跑。

## 6. strict 模式

```sh
./run.sh --strict          # = EIKONAL_STRICT=1
```

打开后：

- `*EIKONAL-STRICT*`：每次成功的 session-edit 后跑 `check-document-invariants`
  + 行索引检查；
- `*STRICT-DOCUMENT-TRANSACTIONS*`：`document-insert/-delete/-replace` 必须在事务内；
- `with-noted-errors` 不再静默吞错，给 `:continue` / `:abort`；
- 命令失败时 `command-outcome` 附 `:debug-report`。

默认全关：普通路径没有每键 O(n) 检查。strict 只用于可疑编辑/场景，不是生产档。

## 7. 打磨判据

指标：startup（warm/cold）、p95 按键、整页刷新、alloc/按键、GC 次数、场景运行
时间、`debug-report` 大小、删除行数、像素 diff。`dev/metrics/baseline.sexp`
记日期、commit、机器。

**只接受“至少一项改善，且没有 >10% 回归”的 polish。** before/after 都要有数字；
没有数字的“感觉快了”不算。

```sh
make metrics              # 写 dev/metrics/latest.sexp
make metrics-compare      # 与 baseline 比，>10% 回归非零退出
make polish               # 写 dev/metrics/polish.sexp（before/after）
make profile FORM='(…)'   # sb-sprof CPU/alloc，top N
make cover                # sb-cover HTML（dev/metrics/cover/）
make snap-diff BEFORE=… AFTER=…   # 像素 diff（容差/区域）
```

## 8. 已知边界

- `debug-report` 的 backtrace 是 SBCL debug info；其他 Lisp 给 NIL 并保留文本。
- `lisp-methods` 的“适用方法”按一个参数问 `compute-applicable-methods`；多参数
  泛型要回 REPL 用 `compute-applicable-methods` 自己问。
- `dev/repro/` 的 headless 场景不覆盖 accept / 键位 / 鼠标；这些仍靠
  `make smoke` 或真实窗口。live restart 的离屏探针验证 agent 路径；人侧
  `lisp-command-restart-toggle` 仍要真实窗口验收。
- strict 只由 `--strict` / `EIKONAL_STRICT=1` 打开，默认 `--dev` 不自动打开。
- 不新增门禁；不写通用测试框架；不在生产路径常开 instrumentation。
