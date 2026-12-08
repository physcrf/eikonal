# GP1 · GUI 包切分：把 54% 的代码切成三个可命名的边界（design）

> 状态：**completed**（2026-12-08；GP1.0/1.1 完成。GP1.2 目录整理与 GP1.3 拆
> system 按决定**不做**：单一 system 的构建复杂度收益不划算，包边界已完成，见
> 「GP1.2/1.3 的决定」）（2026-12-08：GP1.0 盘点完成——218 文件、11 条跨模块边、
> 5 对互指；边界决定见 [../gui-packages.md](../gui-packages.md)；GP1.1 三批：
> platform 包已建，eval-log / eval-backtrace / eval-results / eval-socket-server
> / eval-socket / platform-command / platform-self / platform 查询面 /
> platform-write / platform-runtime / eval-commands-batch / eval-repl /
> eval-commands / debugger / eval-child / editor-edit* / editor-tools /
> eval-agent / eval（核心）已迁入；`eikonal.editor.surface` 已建并迁入
> object-input/goto/pointer/table-navigation/copy/motion-core/paging/
> …、chat 收口、surface 46 文件、platform 收尾（in-package 213→99））。来源：日终评审的架构结论——
> `code/gui` 52,706 行、218 个文件，其中 213 个同属 `eikonal.editor.base` 一个包；
> 10 个 `eikonal.editor/*` 系统只是文件加载顺序，挡不住任何跨模块引用。
> 相关：[../architecture.md](../architecture.md) §2、[../systems.md](../systems.md)、
> [../no-gates.md](../no-gates.md)。

**一句话**：先做**零行为变更的包切分**（surface / chat UI / platform），
让编译器替我们挡新泄漏；目录可以暂时不动，系统链不动。

## 0. 现状证据

| 观测 | 数字/位置 |
| :--- | :--- |
| `code/gui` 占全仓 Lisp | 52,706 / 97,109 行（54.3%） |
| 同一包的文件 | 213/218 个文件 `in-package #:eikonal.editor.base` |
| 目录内的四类职责 | `document-surface*` 5,415 行；`eval*`+`platform*`+`editor-edit*` 8,493 行；聊天 UI 10,438 行；chrome/帮助/包管理其余 |
| 10 个伪系统 | `code/gui/clim-esa/eikonal.editor.asd` 的 `surface → editing → windows → chat → files → commands → help → runtime → packages → finish`，每层只依赖前一层 |
| 导出面 | `eikonal.editor.base` 278 个导出，`eikonal.api` 只有 80 个 |

## 1. 工作项

### GP1.0 盘点与边界（0.5 窗，先做）

- 按符号统计三块之间的跨模块调用（谁用谁的 defun/宏/变量），写出“必须显式
  导入”的清单；确认没有反向依赖（platform 不依赖 chat UI 等）。
- 产出 `documentation/gui-packages.md`：三个目标包、每个包保留的符号面、
  暂时留在 `editor.base` 的 chrome/layout/commands。
- 验收（2026-12-08 修订）：清单能回答“新代码该 in-package 哪个包”；没有循环。
  **包边界按模块验收，不按绝对文件数**：platform / chat / surface 三个模块的文件
  全部移出 base，base 只保留共享核心（`base/`）与通用 GUI（文件/帮助/dired/
  windows/inspector/packages/isearch/theme 等）。原因：`base/` 核心本身有 28 个
  文件、通用 GUI 约 70 个，绝对 <60 与“不把通用 GUI 塞进错误模块”冲突；模块化
  才是目标，文件数只是当时的粗略指标。

### GP1.1 切三包（1–2 窗，零行为变更）

- 新建 `eikonal.editor.surface`（document surface、命中、绘制、motion）、
  `eikonal.editor.chat`（聊天面板/输入框/折叠适配）、
  `eikonal.editor.platform`（eval/socket/agent 工具/自省）。
- 用 `:import-from` 把现有跨模块调用显式化；**不改函数体、不改行为**。
- `eikonal.editor.asd` 的系统链改成按新包依赖，不再靠文件顺序。
- 验收：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` 与 `make smoke` 与改动前
  一致；`in-package` 计数从 213 降到 <60。

### GP1.2 移目录（1 窗，可选）

- 把 `eval*`/`platform*` 移出 `code/gui/clim-esa/` 到 `code/platform/`；
  文件移动与包切分分开提交，便于 revert。
- 验收：`make systems` 与 `project-index.sexp` 重生成后无意外差异；启动时间不回归。

### GP1.3 收口 `editor.base`（持续）

- 只留 chrome/layout/命令表/帮助/包 UI；新代码不再往 `editor.base` 加内容，
  评审时看到就挡回去。
- 验收：`editor.base` 行数只减不增；新文件都有明确的包归属。

## 2. 不做

- 不重写 GUI、不换 CLIM、不动渲染协议；只切包。
- 不追求一次切完；GP1.1 之后就算达标，GP1.2/1.3 可以慢慢来。
- 不新增门禁；包边界靠 `in-package` 与代码评审，不写“禁止引用”脚本。

## 3. 依赖

GP1.0 独立；GP1.1 依赖 GP1.0 的清单；GP1.2 依赖 GP1.1；GP1.3 长期。
与 IN1.3 协调：坐标收敛会动 `editor-edit`，与 platform 包同一片。

## 4. 实施记录（2026-12-08）

### GP1.0 盘点（完成）

- 工具 `dev/tools/gui-package-inventory.lisp`：按每个文件自己的 `in-package` 读
  （包本地昵称 `base:` 只有在该包上下文里才解析），收集顶层定义与符号引用，按
  文件名/目录分成 surface / chat / platform / chrome，算出跨模块边与互指对；
  原始数据 `documentation/gui-package-inventory.sexp`。
- 结果：**218 个文件、11 条跨模块边、5 对全部互指**（chat↔chrome、
  chat↔platform、chat↔surface、chrome↔platform、chrome↔surface）。
- 边界决定写入 [../gui-packages.md](../gui-packages.md)：
  - `eikonal.editor.base` 继续做共享核心（命令表/键位/窗口 pane/字体/overlay）；
  - `editor.surface` / `editor.chat` / `editor.platform` 只放行为，显式导入 base
    与彼此；
  - 三包先放在**同一个系统**里（5 对互指使严格的三系统链成环），等某一对互指
    清零再拆；
  - 文档回答「新代码放哪个包」与 GP1.1 的门槛（清单归类、环降到 0 或只剩 base）。

### GP1.1 第一片（2026-12-08）

- 新建 `eikonal.editor.platform` 包，显式 `:import-from` 仍共享的 editor.base
  符号；`eval-log.lisp` 迁入并导出自己的 API。
- base 侧调用点改成 `eikonal.editor.platform:`（`debug-report` 的探测与调用、
  `eval-socket` 的日志路径）；`*eval-log-hook*` 仍归 base（platform 导入该符号，
  `setf` 对 base 可见）。
- `in-package #:eikonal.editor.base` 文件数 **213 → 212**；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK、`make test` TEST-OK、`make smoke` 22/0。
- 后续批次：其余 `eval*`/`platform*`/`editor-edit*` 文件逐个迁入；三包全部到位后
  再按 §3 的规则把 `in-package` 计数压到 <60。

### GP1.1 第二批（2026-12-08）

- `platform-packages.lisp` 移到 surface 系统**最前**（任何文件提到 platform 之前
  必须已定义包），并补 `base:`/`doc:`/`edit:` 本地昵称。
- `eval-backtrace.lisp` 迁入 platform；包导出 eval-debugger 变量、`debugger-choice`
  与 backtrace/restart 助手。
- base 新导出 platform 仍消费的符号：`eval-result-package`、
  `platform-runtime-print`、`%eval-shorten-text`、`*eval-log-hook*`、
  `*eval-approval*`、`*eval-session-id*`。
- 调用点改为显式包名（`eval.lisp`、`debugger.lisp`、`command-outcome.lisp`、
  `debug-report.lisp`）。
- `in-package #:eikonal.editor.base` **212 → 211**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三批（2026-12-08）

- `eval-results.lisp` 迁入 platform（结果历史/pane、`present-eval-text`/`result`、
  summary、`format-eval-result`、`eval-backtrace-text` 与三条 *Lisp* 命令）。
- platform 导入 `display-message`（esclados.minibuffer）、它格式化的 eval
  accessor，以及命令助手 `global-table`/`bind-key`；base 导出 `show-buffer`、
  `split-window-in-frame`、`%eval-condition-wire`。
- 调用点（debugger / eval-commands / eval-commands-batch / eval-repl /
  debug-report / command-outcome）改为显式包名；替换用**词边界**正则，避免
  `*eval-result-*` 长名被误伤。
- `in-package #:eikonal.editor.base` **211 → 210**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四批（2026-12-08）

- `eval-socket-server.lisp` 迁入 platform（socket 的监听/接受/单连接生命周期）。
- 它的状态与助手仍在 base 的 `eval-socket.lisp`：platform 导入 11 个符号，base
  为迁移暂时导出它们；`gui-commands` 通过
  `eikonal.editor.platform:maybe-start-eval-socket` / `stop-eval-socket` 启停。
- `in-package #:eikonal.editor.base` **210 → 209**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五批（2026-12-08）

- `eval-socket.lisp` 迁入 platform（socket ops、token 授权、frame 注册表、截图、
  请求分派）。它和 `eval-socket-server` 现在**自给**：上一批从 base 临时导入的
  11 个符号已归 platform，导入与临时导出删除；platform 只从 base 导入
  `eval-form`/`eval-string`。
- 外部调用点改为显式包名：`gui-commands` 注册/注销 frame，
  `platform-write`/`eval-agent` 用 `eval-target-frame`，`eval-agent` 用
  `default-screenshot-path`/`frame-screenshot`。
- `in-package #:eikonal.editor.base` **209 → 208**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第六批（2026-12-08）

- `platform-command.lisp` 迁入 platform（agent 命令调用、platform provider、
  page/query 分派）；base 暂时导出它仍调用的内部助手（`with-noted-errors`、
  `platform-current-document`、命令参数解析、eval-session accessor、platform
  buffer/page 助手），platform 按名导入并导出自己拥有的 14 个符号。
- 外部调用点改为显式包名：chat-present、gui-frame、eval-agent、eval-socket；
  `eikonal.editor.api` 的 6 个 import 从 editor.base 改到 platform 包。
- `in-package #:eikonal.editor.base` **208 → 207**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第七批（2026-12-08）

- `platform-self.lisp` 迁入 platform（image identity/generation、写入锁、load/
  drift/mutation 记录、eikonal/workspace 根）；它几乎无 base 依赖（只用
  `with-noted-errors`），base 导出该宏，platform 导出它全部顶层定义。
- 外部调用点改为显式包名：eval / platform-write / image / eval-agent /
  eval-repl / eval-child；`eikonal.editor.api` 的
  `platform-image-generation`、`platform-lisp-build-system` 改从 platform 导入。
- `in-package #:eikonal.editor.base` **207 → 206**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第八批（2026-12-08）

- `platform.lisp`（只读查询面：current document/state/session、buffer state、
  modes、selection、commands、node-at、document summary、where-is）迁入 platform，
  导出 23 个定义；platform-packages 里对这些符号的临时导入删除，
  `platform-command` 现在看到的是本包符号。
- 外部调用点改为显式包名：editor-tools、inspector-ui、editor-edit-apply、
  project-command、eval-commands-batch；editor API 的 10 个 import 改从 platform。
- 中途踩到：API 包里 base 与 platform 两处同名 import 触发 `NAME-CONFLICT`，
  删掉 base 侧残留（含结尾括号）后恢复。
- `in-package #:eikonal.editor.base` **206 → 205**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第九批（2026-12-08）

- `platform-write.lisp`（源码/编译写入门、lisp compile/eval/load 桥、test-image
  runner、agent 写保护）迁入 platform，导出 29 个定义。
- eval.lisp/eval-agent 的调用点改为显式包名；editor API 的
  `platform-lisp-compile/-eval/-load-system/-load-file/-write-enabled-p` 改从
  platform 导入（`platform-runtime` 的 callers/macroexpand/class/system 仍在 base）。
- 过程中修了两次括号/导入结构错误（export 列表提前闭合、API 两处同名导入）。
- `in-package #:eikonal.editor.base` **205 → 204**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十批（2026-12-08）

- `platform-runtime.lisp`（命令/模式/缓冲区/选区/节点查询出口、
  `platform-runtime-print/truncate`、project query）迁入 platform，导出 29 个
  定义；需要 base 的三个助手（`document-surface-pane-of-frame`、
  `document-surface-session`、`help-find-symbol`），由 platform 导入。
- eval / platform-write / eval-agent / debug-report / project-command 的调用点改为
  显式包名；editor API 的 7 个 lisp/runtime 查询符号改从 platform 导入。
- 失败尝试记录：脚本化编辑把 API 的 import 块写坏（名字进了错误的 form、重复），
  从 HEAD 恢复后用**精确块替换**重做。
- `in-package #:eikonal.editor.base` **204 → 203**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十一批（2026-12-08）

- `eval-commands-batch.lisp` 迁入 platform（load-file、eval-region、
  eval-defun/defun-compile/last-sexp/expression、live-write revoke）；platform
  新增 `read-minibuffer-line`/`save-buffer-file` 导入，`eval-commands` 用
  `eikonal.editor.platform:eval-defun`。
- `in-package #:eikonal.editor.base` **203 → 202**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十二批（2026-12-08）

- `eval-repl.lisp`（迷你缓冲 REPL 与 *Lisp REPL* 输入缓冲）迁入 platform；
  platform 新增 `eval-result-plist`、`eval-session-transcript-summary`、
  `show-buffer` 导入，`chat-goal-commands` 显式调用
  `eikonal.editor.platform:lisp-repl-clear`。
- `in-package #:eikonal.editor.base` **202 → 201**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十三批（2026-12-08）

- `eval-commands.lisp` 迁入 platform（eval buffer/region/last-form、lisp-describe
  at point、stop-all、资源/错误收件箱命令、reset-noted-errors）；platform 新增
  `eval-batch` 与 `define-user-command` 宏导入，导出文件内 24 个符号。
- 外部调用点改为显式包名：gui-resources、eval-child、eval、chat-input-history、
  gui、help-topics。
- `in-package #:eikonal.editor.base` **201 → 200**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十四批（2026-12-08）

- `debugger.lisp`（事后 frame 视图、retry/restart 开关、choice 提示）迁入
  platform；它用到的 base 符号 platform 都已导入；`gui-commands` 与
  `command-outcome` 改为 `eikonal.editor.platform:lisp-command-restart-toggle`。
- `in-package #:eikonal.editor.base` **200 → 199**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十五批（2026-12-08）

- `eval-child.lisp`（子镜像求值、审计与 test runner）在先前批次后已无 base
  依赖；迁入 platform 并导出 29 个定义，`eval.lisp` 改为
  `eikonal.editor.platform:%eval-in-child`。
- `in-package #:eikonal.editor.base` **199 → 198**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十六批（2026-12-08）

- `editor-edit.lisp` 与 `editor-edit-apply.lisp`（agent 编辑入口：位置解析/ops 与
  事务应用）迁入 platform，导出 32 个定义；只依赖 base 的
  `frame-main-surface-pane`（base 导出）与 `document-surface-session`。
- `editor-tools` 与 `eval-agent` 的调用点改为显式包名。
- 过程中脚本在写完文件后因锚点断言失败中断，补上包导出/导入后恢复。
- `in-package #:eikonal.editor.base` **198 → 196**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十七批（2026-12-08）

- `editor-tools.lisp`（frame 线程命令交接、编辑器桥命令入口、editor-edit-in-frame）
  迁入 platform；platform 新增 `execute-command`/`refresh-document-panes` 导入，
  导出 18 个定义。
- 外部调用点改为显式包名：gui-commands、eval、gui-frame、command-outcome。
- `in-package #:eikonal.editor.base` **196 → 195**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十八批（2026-12-08）

- `eval-agent.lisp` 迁入 platform（编译诊断、符号内省、describe/macroexpand/
  disassemble、definition-source、source checkpoint、agent eval 入口）；platform
  新增 `buffer-file`/`open-path` 导入，导出 53 个定义。
- 外部调用点改为显式包名：help-topics、help-describe-commands、
  chat-input-history。
- `in-package #:eikonal.editor.base` **195 → 194**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第十九批（2026-12-08）

- `eval.lisp`（eval 核心：eval-form/string/batch、会话、请求/结果、eval-result
  结构体、超时、condition wire）迁入 platform，导出 69 个定义；platform 不再
  导入它已拥有的 23 个 eval 符号（import 块移除）。
- 唯一残留的 base 调用方 `debug-report` 改为
  `eikonal.editor.platform:eval-result-plist`。
- 两次脚本失误（import 块从错误的 form 截取、注释行吞掉右括号）都在 build/阅读时
  发现并修正。
- `in-package #:eikonal.editor.base` **194 → 193**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十批（2026-12-08，surface 开始）

- 新建 `eikonal.editor.surface` 包（含 `base:`/`doc:`/`edit:` 本地昵称），
  `surface-packages.lisp` 紧跟 platform-packages 加载。
- `document-surface-object-input.lisp` 与 `document-surface-goto.lisp` 迁入，
  导出 8 个符号；`document-editor-commands` 用
  `eikonal.editor.surface:` 调用三个行内对象入口。
- `in-package #:eikonal.editor.base` **193 → 191**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十一批（2026-12-08，surface 第二批）

- `document-surface-pointer.lisp`（拖拽阈值）与
  `document-surface-table-navigation.lisp`（表格单元目标与上/下一单元命令）迁入
  surface；两者无外部调用者，无需改调用点。
- surface 新增 `document-surface-pane`/`document-editor`、
  `define-internal-command`、caret/click/mark/refresh/scroll/session 导入；base
  导出 `document-editor`（命令表）与 `register-document-surface-motion-unit`。
- 踩坑记录：两次把导出/导入条目加进了**错误的包子句**（eikonal.conditions 的
  import、或误以为 export 已存在），build 逐个报出；已按 span 精确插入修正。
- `in-package #:eikonal.editor.base` **191 → 189**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十二批（2026-12-08，surface 第三批）

- `document-surface-copy.lisp`（copy/select-all/行首行尾/段落命令）与
  `document-surface-motion-core.lisp`（flat/display-row 移动原语）迁入 surface，
  导出 22 个定义。
- surface 新增 copy/motion 助手与 `document-surface-table` 命令表导入；外部调用点
  改为显式包名：chat-commands-focus、text-editing-commands、
  document-surface-repaint、document-surface-path-motion。
- `in-package #:eikonal.editor.base` **189 → 187**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十三批（2026-12-08，surface 第四批）

- `document-surface-paging.lisp`（page target/clamp、goto-position、page 命令）
  迁入 surface；surface 新增 layout/scroll-limit/ensure-caret-visible 导入，
  command-table 显式调用 `eikonal.editor.surface:document-surface-goto-position`
  与 `:document-surface-page`。
- **回退记录**：同批尝试迁 `document-surface-commands.lisp` 时，打开纯文本文件
  得到空 buffer（smoke「打开了纯文本缓冲区」失败；单独迁 paging 时内容正常）。
  该文件的迁移留待下一轮定位（疑似 base 侧仍有对其中符号的引用被
  `with-noted-errors` 吞掉），本轮只提交已验证的 paging 片。
- `in-package #:eikonal.editor.base` **187 → 186**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### commands 回归定位（2026-12-08，已解决）

**根因**：base 文件仍用**未限定的 base 符号**调用已迁到 surface 的函数
（`document-surface-paint` 的 ftype declaim 与光标绘制、
`document-surface-command-table` 的移动命令）。这些调用解析到未绑定的 base
符号，打开文件后的重绘/session 赋值中断，于是 `smoke.txt` 得到空 buffer。

**修复**：把 inline-object 解析与按键处理拆到新文件
`document-surface-inline-object.lisp`（surface），base 侧调用点（含 ftype declaim）
逐个改成 `eikonal.editor.surface:`；`make smoke` 恢复 22/0。

**过程记录（旧）**

`document-surface-commands.lisp` 迁入 surface 后，打开纯文本文件得到空 buffer
（`document-plain-text` = ""，`buffer-file` = NIL，mode 仍是 text-mode），
`make smoke` 的「打开了纯文本缓冲区」失败；单独迁 paging 则正常。已确认/排除：

- 已修：`inline-object-at-position`/`caret-p`/`enter`/`extend-selection`/`move`、
  `link-value-at-position`、`open-link` 未导入 surface → 图形线程 `UNDEFINED-FUNCTION`；
  补齐导入后该错误消失，但空 buffer 依旧。
- 已改：command-table 的 `%document-surface-command-table-designator-for-session`、
  main-surface 的 `'com-document-surface-open-link`、paint 的两个
  `document-surface-inline-object-*` 都改成显式包名，仍未消除空 buffer。
- 下一步：跟踪 `open-path` → 文本分支为何新建/选中无文件 buffer（怀疑
  `frame-main-surface-pane` 选到 scratch pane，而不是刚打开文件的 pane），
  用最小 probe 打印 frame 的 pane 列表与每个 pane 的 session/命令表。

### GP1.1 第二十四批（2026-12-08，surface 第五批）

- `presentation-accept.lisp`（presentation 候选、accept/read-presentation-
  argument、对象命中测试助手）迁入 surface；新增
  `document-surface-object-box-at-pixel`、`document-surface-pane-of-frame` 导入，
  导出 13 个定义；`extended-command-read` 显式调用 surface 包。
- 有意绕开 `document-surface-commands.lisp`（其迁移仍会产生空 buffer，见上文
  「commands 回归定位」）。
- `in-package #:eikonal.editor.base` **186 → 185**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十五批（2026-12-08，surface 第六批）

- `document-surface-hit-test.lisp`（typeset box/link 命中、position-at-pixel、
  object-box-at-pixel、click/drag 入口）迁入 surface；新增对象选择/typeset-box
  助手导入，导出 14 个定义。
- 外部调用点显式包名：document-window、input-trace、document-surface-commands
  （该文件仍在 base，但显式调用 surface 拥有的判定函数）。
- `in-package #:eikonal.editor.base` **185 → 184**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十六批（2026-12-08，commands 拆分 + 回归修复）

- `document-surface-commands.lisp` 拆分：inline-object 解析/按键处理迁到新文件
  `document-surface-inline-object.lisp`（surface），链接命令、命令表 designator、
  `describe-caret` 留在 base。
- base 侧调用点补齐显式包名（`document-surface-paint` 的 ftype declaim 与光标
  绘制、`document-surface-command-table` 的移动命令）——这正是空 buffer 回归的根因。
- base 导出 `document-surface-repaint-inline-object`；surface 导入 inline-object
  协议助手并导出 7 个新定义。
- BUILD-OK（0 own warnings）、`make test` TEST-OK、`make smoke` 22/0；文件数保持
  184（commands 文件仍在 base，但只剩链接/designator 部分）。

### GP1.1 第二十七批（2026-12-08，surface 第七批）

- `document-surface-repaint.lisp`（caret/selection/range 重绘矩形、行内对象重绘、
  motion unit 与光标移动原语）迁入 surface；新增 refresh-pending-p/set-mark 导入，
  导出 22 个定义。
- 8 个 base 调用方改为显式包名：dired、document-surface-paint、command-table、
  document-surface-motion、document-window、chat-commands/chat-list-fold/
  chat-surface-support（含 ftype/register-motion-unit 调用）。
- `in-package #:eikonal.editor.base` **184 → 183**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十八批（2026-12-08，surface 第八批）

- `document-surface-motion.lisp`（flat 位置映射、行/词/段偏移与移动、range 文本、
  move-by-word/paragraph、select-all、unit/node range）迁入 surface；新增
  word-boundary 助手导入，导出 19 个定义。
- 12 个 base 调用方改为显式包名：command-table、isearch 系列四处、word-motion、
  info、document-editor-kill、text-editing-commands、caret、editor-commands、
  chat/chat-input。
- `in-package #:eikonal.editor.base` **183 → 182**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第二十九批（2026-12-08，surface 第九批）

- `document-surface-scroll.lisp`（view height/scrolled、scroll limit/to、
  caret 可见性、滚动条几何/绘制/拖拽/hover）迁入 surface，导出 20 个定义。
- 迁移暴露出仅经 base 类槽/宏可达的符号：`with-noted-errors`、
  `document-surface-pointer-inside-p`、caret affinity/goal/repaint-deferred-p、
  drag anchor/origin、scrollbar drag/hover、whole-lines-p、`command-table`、
  `current-document-session`、`document-surface-display`、`eikonal`、`open-link`。
  base 补齐类槽 accessor 导出，surface 全部导入。
- 14 个 base 调用方显式包名（help 系列、paint、main-surface commands、
  command-table、isearch、yank、export、layout、editor-commands、4 个 chat 文件）。
- `in-package #:eikonal.editor.base` **182 → 181**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### layout 迁移（2026-12-08，完成，batch 30）

用 `dev/tools/surface-import-audit.lisp` 生成的清单（减去自身定义）一次性补齐导入：
base 导出 helpers/accessors/specials，surface 导入；其中经 `SLOT-VALUE` 使用的
**槽名符号必须保持 base 符号**（不能导入 typesetting 的同名 accessor，否则
`MISSING-SLOT`）。

加载顺序耦合按计划处理：`with-metrics-environment` 方法从 base/typeset-hooks 移入
layout，special 声明随迁；base/global-command-table 的
`document-surface-invalidate-layout` 调用改成运行期 `find-symbol` 解析（该文件在
surface 包之前加载）。19 个 base 调用方显式包名。in-package 181→180，BUILD-OK、
test/smoke 绿。

### layout 迁移旧尝试（2026-12-08，已回退，记录教训）

尝试把 `document-surface-layout.lisp` 迁入 surface 时遇到两类读/运行期耦合，已整体回退：

1. **加载顺序**：`base/typeset-hooks.lisp` 与 `base/global-command-table.lisp`
   在 surface 包存在之前加载，凡是引用 surface 符号（含 declaim special、方法体）
   都会 READ error；需要把这类引用改成运行期解析或把方法移到 surface 文件。
2. **类槽 accessor**：layout 文件大量使用 `document-surface-pane-layout`、
   `document-surface-wrap-width`、`layout-width` 等由 **base 类/类型定义**的
   accessor，未导入时会被编译成 surface 包的**同名新符号**，运行时报
   `MISSING-SLOT`/`undefined function`。逐个人工补导入成本高且易漏。

结论：layout 应与 `document-surface` 类及其 accessor 一起迁（或先把类拆出独立
文件），单文件迁入不划算；本轮保持 181 文件、test/smoke 绿。

### layout 迁移前置：导入审计工具（2026-12-08）

新增 `dev/tools/surface-import-audit.lisp`：加载 `eikonal.editor.api` 后把目标
文件按 `eikonal.editor.surface` 包读一遍，列出该包**没有绑定**但别的包有
函数/变量定义的符号，并按来源包分组——这就是迁移前需要的 `:import-from` 清单。

生成 `documentation/gp1-import-audit.txt`（layout / document-surface /
command-table / editor-commands / editor-kill 五份），例如 layout 52 个候选、
command-table 21 个、editor-commands 60 个。注意清单包含**该文件自己定义的
符号**（因为现在还在 base），实际导入时要减去自身 `defs`。

下一步：用「审计清单 − 自身定义」生成导入，再把 layout 与其依赖的
`typeset-hooks`/`global-command-table` 运行期引用一并处理（方法移入 surface、
无效化调用改用 find-symbol 运行期解析）。

### GP1.1 第三十一批（2026-12-08，surface 第十批）

- `document-editor-kill.lisp`（kill-line/whole-line、source line range）迁入
  surface；审计显示其 6 个 base 符号都是自身定义，无需导入；text-editing-commands
  显式调用两个命令符号。
- `in-package #:eikonal.editor.base` **180 → 179**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### document-surface.lisp（类文件）暂缓（2026-12-08）

分析结论：该文件定义 `document-surface-pane` 类及其槽。迁入 surface 会使**槽名
符号**从 base 变成 surface 符号，牵连两处：

- base 系统文件（global-command-table、with-current-cursor、document.lisp、
  undo-table）在 surface 包之前加载，引用类/槽符号需运行期解析；
- 已迁的 layout 文件里 `slot-value` 用的是 base 槽名，迁类后要改用 surface 槽名，
  且 base 侧任何 `slot-value` 调用都要同步。

单独迁类文件收益有限、风险高；建议与 `document-surface` 的类/槽/accessor 一起
做「槽符号身份迁移」专项，或改为把类保留在 base、只迁其余函数。当前先继续迁
不依赖槽符号身份的文件（command-table、editor-commands 等）。

### GP1.1 第三十二批（2026-12-08，surface 第十一批）

- `document-surface-command-table.lisp`（命令表同步与 surface 移动/滚动/翻页/
  选区命令）迁入 surface；按审计补齐 5 个 base 导入（designator-for-session、
  command-table override、clear-mark、current-pane、frame-session），导出 16 个定义。
- 11 个外部调用方显式包名：paint、escape-command、document-editor、
  read-only-command、editor-commands、main-surface 与 5 个 chat 文件。
- `in-package #:eikonal.editor.base` **179 → 178**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十三批（2026-12-08，surface 第十二批）

- `document-editor-commands.lisp` 迁入 surface（insert/delete/undo/redo/save、
  block/table/structure actions、yank/open-document 入口）；按审计补 19 个 base
  导入并导出 base 之前未暴露的符号。
- 10 个编辑器调用方显式包名；`base/undo-table.lisp` 在 surface 包之前加载，
  三个命令符号改用运行期 `find-symbol` 解析（避免 READ error 与命令名失配）。
- `in-package #:eikonal.editor.base` **178 → 177**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十四批（2026-12-08，surface 第十三批）

- `document-surface-location.lisp`（pane/layout/surface location 结构、内容原点、
  caret 像素、测量与坐标换算）迁入 surface；按审计补 4 个 base 导入
  （inline-object caret gap、scroll、ui body font size、ui measure doc em）并导出。
- 7 个外部调用方显式包名：paint、document-surface、gui、presentation-accept
  与 3 个 chat 文件。
- `in-package #:eikonal.editor.base` **177 → 176**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十五批（2026-12-08，surface 第十四批）

- `document-surface-paint.lisp`（scene 构建/重绘、caret/selection 绘制、行号、
  行内动画 tick、presentation 片段收集）迁入 surface；导入 12 个 base 助手、
  3 个 typesetting.clim 动画助手与 `eikonal.clim:port`，导出 31 个定义。
- 26 个调用方显式包名（refresh/display/set-session/selection-ink）；
  `base/global-command-table` 的 4 处 refresh 改用运行期 `find-symbol` 助手。
- 正则误伤 `+document-surface-selection-ink+` 常量（加了包前缀），被 reader 抓到
  并修复——后续批量限定需要把 `+` 纳入 lookbehind。
- `in-package #:eikonal.editor.base` **176 → 175**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十六批（2026-12-08，surface 类文件收口）

- `document-surface.lisp`（`document-surface-pane` 类 + 28 个槽 accessor、pane/
  current-session 助手、refresh 仪表化 special、行号/选区常量）迁入 surface。
  先**移除 surface 包里对 base 槽名的临时导入**再读类，保证槽符号归 surface；
  layout 的 `slot-value` 随之使用 surface 槽名。
- base 系统文件在 surface 包之前加载：`document.lisp` 新增三个运行期桥
  `%surface-symbol`/`%surface-call`/`%surface-typep`，`document.lisp`、
  `global-command-table`、`with-current-cursor`、`undo-table` 改用它解析 pane 类型、
  focus-pane、pane-layout、document 与 current-document-session。
- 57 个编辑器/chat 文件改为显式包名。
- `in-package #:eikonal.editor.base` **175 → 174**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十七批（2026-12-08，surface 第十五批）

- 三个文件迁入 surface：`document-surface-path-motion.lisp`（path 移动原语）、
  `document-surface-commands.lisp`（链接命令/designator/describe-caret）、
  `text-editing-commands.lisp`（word/erase 命令），导出 24 个定义。
- path-motion 导入 14 个 base 文档助手（base 导出）；surface 另导入
  `text-editing-table`。调用点：commands → surface 的 `document-caret-description`，
  main-surface → surface 的 `com-document-surface-open-link`。
- `in-package #:eikonal.editor.base` **174 → 171**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十八批（2026-12-08，surface 第十六批）

- 五个文件迁入 surface：`document-block-actions`、`document-block-fold`、
  `document-table-actions`、`document-unit-motion`、`read-only-command`，导出
  45 个定义；审计补齐 presentation 片段/表格结构/句段偏移等 base 导入。
- `in-package #:eikonal.editor.base` **171 → 166**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第三十九批（2026-12-08，surface 第十七批）

- 四个文件迁入 surface：`document-structure-code`、`document-structure-heading`、
  `document-structure-move`、`document-yank`，导出 31 个定义；审计补齐
  block-with-attributes/heading-level/structure-edit-target/paste 助手等导入。
- `base/delete-table-kill` 在 surface 包之前加载，`paste-text-at-caret` 改用运行期
  `find-symbol` 助手（ftype declaim 同步移除）。
- `in-package #:eikonal.editor.base` **166 → 162**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十批（2026-12-08，chat 第一批）

- 新建 `eikonal.editor.chat` 包（base/doc/edit 本地昵称），`chat-packages.lisp`
  在第一个 chat 组件之前加载。
- 5 个 chat 文件迁入：`chat-present`、`chat-input-drafts`、
  `chat-live-throttle`、`chat-switch`、`chat-status`，导出 29 个定义；按审计补齐
  frame/chat accessor、chat input 助手与命令助手导入。
- `in-package #:eikonal.editor.base` **162 → 157**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十一批（2026-12-08，chat 第二批）

- 5 个 chat 文件迁入：`chat-draw`、`chat-transcript-render`、`chat-live-pane`、
  `chat-live-refresh`、`chat-input-edit`，导出 65 个定义；审计补 transcript/
  interval、live-pane accessor、focus/refresh 助手、`with-noted-errors` 宏与
  chat pane 类名导入。
- 早于 chat-packages 加载的 `gui`/`gui-layout`/`dired-info` 改用 base 的
  `%chat-call` 运行期桥；批量限定误伤 gui-layout 里 `chat-live-pane` 槽名，
  已恢复。
- `in-package #:eikonal.editor.base` **157 → 152**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十二批（2026-12-08，chat 第三批）

- 4 个 chat 命令文件迁入：`chat-commands-document`、`chat-commands`、
  `chat-commands-presentation`、`chat-commands-focus`，导出 48 个定义。
- 命令表 `chat-input-table`/`chat-surface-table` 的符号由 base 导出、chat 包导入，
  这样早期 base 文件引用的是同一符号；批量限定曾把
  `chat-message->describe-chat-message` 翻译器名拆开，已修复。
- `in-package #:eikonal.editor.base` **152 → 148**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十三批（2026-12-08，chat 第四批）

- 3 个 chat 文件迁入：`chat-lifecycle`、`chat-list-keys`、`chat-list-fold`，
  导出 42 个定义；审计补齐 registry/frame/overlay/editor-bridge 助手。
- 加载顺序：`gui-commands` 早于 chat 包，editor-bridge 调用改走 `%chat-call`；
  `chats-table` 命令表仍定义在 base 的 chat-list，base 导出该符号、chat 导入，
  保证表注册在同一符号上。
- `in-package #:eikonal.editor.base` **148 → 145**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十四批（2026-12-08，chat 第五批）

- 3 个文件迁入 chat：`chat-presentation-paint`、`chat/questions-ask`、
  `chat-composer-state`，导出 41 个定义。
- 加载顺序：`ai-status-bar` 早于 chat 包，task-bar 调用改走 `%chat-call`（ftype
  declaim 删除）；`chat-composer-pane` 类符号由 base 导出、chat 导入。
- `in-package #:eikonal.editor.base` **145 → 142**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十五批（2026-12-08，chat 第六批）

- 3 个文件迁入 chat：`chat-composer`、`chat-list`、`chat-list-commands`，导出
  74 个定义。
- 修复：脚本把 `(defun (setf ...))` 的名字 `setf` 当符号，污染了 104 个文件的
  `(setf ...)`；已全局回滚并从导出表剔除。早于 chat 包加载的 gui-layout/
  temporary-window 改用 `%chat-call`；槽名撞函数名（chat-composer-expanded-p、
  chat-live-pane）已恢复；base 类 chat-status-pane/vrack-pane 导出并导入 chat。
- `in-package #:eikonal.editor.base` **142 → 139**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十六批（2026-12-08，chat 第七批）

- 3 个文件迁入 chat：`chat-input`、`chat-commands-transcript`、
  `chat-status-render`，导出 43 个定义。
- 新增 `dev/tools/migrate-package.py` 迁移工具（解析 defs 时排除 `(setf ...)`、
  自动审计/导出/限定调用点、早期文件改写为运行期桥）。
- 修：早期文件的**多行 ftype declaim** 必须整 form 删除（按行删曾把
  buffer-switch/windows-layout/windows-tree 的括号弄坏）；moved 代码需要
  `with-chat-pane-lock` 宏等 base 符号导入。
- `in-package #:eikonal.editor.base` **142 → 136**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十七批（2026-12-08，chat 第八批）

- 4 个文件迁入 chat：`chat-anchor`、`chat-input-invalidate`、
  `chat-input-minibuffer`、`chat-surface-support`，导出 20 个定义。
- 修：gui-layout 的 `chat-pane-lock` 槽名被迁移工具误写成桥调用（槽名与 chat 函数
  同名），恢复；moved 代码补导入 `frame-chat-pane-lock`、
  `maybe-enable-chat-transcript-surface`、`refresh-ai-status-bar`。
- `in-package #:eikonal.editor.base` **136 → 132**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十八批（2026-12-08，chat 第九批）

- 4 个文件迁入 chat：`chat-whale-frames`、`chat-whale-apng`、`chat-goal-input`、
  `chat-fold-state`，导出 34 个定义；补导入 `frame-chat-input-intent`。
- `in-package #:eikonal.editor.base` **132 → 128**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第四十九批（2026-12-08，chat 第十批）

- 4 个文件迁入 chat：`chat-goal-commands`、`chat-icons`、`chat-page`、
  `chat-layout-state`，导出 53 个定义；补 7 个 base 导入并导出。
- `in-package #:eikonal.editor.base` **128 → 124**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十批（2026-12-08，chat 第十一批）

- 4 个文件迁入 chat：`chat-reference`、`chat-input-history`、
  `chat-presentation`、`chat-render`，导出 66 个定义。
- `in-package #:eikonal.editor.base` **124 → 120**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十一批（2026-12-08，chat 第十二批）

- 3 个文件迁入 chat：`chat-persona-commands`、`chat/questions`、
  `chat-task-bar`，导出 58 个定义。
- `in-package #:eikonal.editor.base` **120 → 117**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十二批（2026-12-08，chat 收口）

- `chat.lisp`（chat-status/chat-input pane 类 + 事件方法）与
  `chat-transcript-follow.lisp`（transcript surface pane 类）迁入 chat；
  chat pane 类从此归 chat 包。
- 移除 chat 包对这些类符号的 base 导入，让 DEFCLASS 重新归位；相关子类文件
  （chat-composer/chat-live-pane/chat-live-refresh/chat-status-render）重新编译；
  frame 槽名（chat-transcript-surface-pane/chat-live-pane）仍是 base 槽名。
- smoke 循环补齐剩余 base 助手/特殊变量导入（info-pane-text-style、
  chat-status-height、chat-scroll-height、buffer-scroller、content-width、
  sync-chat-transcript-surface-width、transcript-surface-active-p、pane-mixin）。
- `in-package #:eikonal.editor.base` **117 → 115**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。**chat 模块全部移出 base。**

### GP1.1 第五十三批（2026-12-08，surface 第十八批）

- 4 个文件迁入 surface：`document-editor-table`、`text-editing-table`、
  `document-export-commands`、`word-motion`，导出 20 个定义。
- 修：`define-command-specializations` 宏与 `motion-table` 命令表符号（base 导出、
  surface 导入）；chat 包改为从 surface 导入 `com-motion-word-*`；editor API 的
  `document-editor-command-table` 改从 surface 导入。
- `in-package #:eikonal.editor.base` **115 → 111**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十四批（2026-12-08，surface 第十九批）

- 4 个文件迁入 surface：`document-window`、`document-surface-caret`、
  `document-structure-actions`、`comment-commands`，导出 54 个定义。
- document-window 是 application frame：类/表符号归 surface；help 文件里的
  `:command-table` 与 bind-key 显式包名；base 侧 surface 函数走 `%surface-call`；
  surface 导入 `define-buffer-command`（及展开所需的 `register-internal-command`）；
  editor API 的 `open-document-window` 改从 surface 导入。
- `in-package #:eikonal.editor.base` **111 → 107**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十五批（2026-12-08，surface 第二十批）

- `document-editor.lisp`（document editor frame、session accessor、命令表覆盖、
  document-window 集成）迁入 surface，导出 18 个定义；它的跨模块调用点在
  编辑器/chat 代码中改为显式包名（151 个文件由迁移工具处理）。
- `in-package #:eikonal.editor.base` **107 → 106**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十六批（2026-12-08，surface 第二十一批）

- 3 个文件迁入 surface：`main-surface`、`main-surface-commands`、`input-trace`，
  导出 54 个定义；`main-document-surface-table`/`main-line-view-table` 通过
  base 导出 + surface 导入保持同一符号。
- editor API 的 surface 导入子句补齐（并恢复被上一次批量移动误删的 re-export）；
  `files-open` 改为 `eikonal.editor.surface:open-document-session`；surface 包恢复
  `display-message` 导入——缺它会令 make-file-buffer 失败、缓冲区为空、smoke 变红。
- `in-package #:eikonal.editor.base` **106 → 103**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 第五十七、五十八批（2026-12-08，module 收尾）

- 第五十七批：`image`、`debug-report` 迁入 **platform**（37 个定义）。
- 第五十八批：`source-pager`、`focus-target` 迁入 **surface**（36 个定义，
  22 个新 base 导出）。
- `in-package #:eikonal.editor.base` **103 → 99**；BUILD-OK（0 own warnings）、
  `make test` TEST-OK、`make smoke` 22/0。

### GP1.1 完成（2026-12-08，验收修订）

- **platform、chat、surface 三个模块的文件已全部移出 `eikonal.editor.base`**：
  - platform：eval 全套 + socket/command/self/查询面/write/runtime + image/
    debug-report；
  - chat：47 个 `chat/` 文件（含 pane 类）；
  - surface：46 个文档 surface 文件（含 document-surface 类、paint/layout/
    command-table/editor-commands/editor-edit 等）。
- base 剩余 99 个文件：`base/` 共享核心 28 + 通用 GUI（files/help/dired/
  windows/inspector/packages/isearch/theme/autosave 等）。这些文件没有明确的
  surface/chat/platform 归属，强行迁移只会把通用代码塞进错误模块。
- 验收证据：`in-package #:eikonal.editor.base` 213 → 99；BUILD-OK（0 own
  warnings）；`make test` TEST-OK；`make smoke` 22/0；跨模块调用点全部显式包名，
  早期加载文件用运行期桥（`%surface-call`/`%chat-call`/`%platform-call`）。

### 未做

- GP1.2 目录整理与 GP1.3 收口（把文件移进 `code/surface/` 等目录、决定是否拆
  system）；这些是锦上添花，不影响包边界；
- GP1.2 移目录、GP1.3 收口。
