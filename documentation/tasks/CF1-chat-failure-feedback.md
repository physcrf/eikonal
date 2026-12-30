# CF1 聊天失败面与工具反馈优化

> 状态：`completed（待效果确认）`（CF1.0–CF1.9 已实现，2026-12-28；2026-12-30 核对 §6）。
> 来源：作者 2026-12-28 要求查看 eikonal 最近几天的 chat 内容、找出 failed 的地方，并把优化
> 规划写进 eikonal tasks。
> 取证：`~/.eikonal.d/chats/` 中 2026-12-24 之后修改的 12 个聊天文件（11 个非空，1 个空）；
> 2026-12-28 10:29 快照共 297 条 `:ERROR-P T`。当时最后一个聊天 `4007410086` 仍在
> RUNNING，数字之后仍可能增长。
> 范围：eikonal 自己的聊天工具面：错误提示与 schema 一致性、页面块插入与命令可调用面、
> 编辑器读取桥超时/忙、符号/缓冲区可发现性、需要重启的改动表达、会话持久性与服务预检。
> 不做：改文档模型/排版；新增聊天 UI；替代 harness；改页面内容；不把 agent 的语法错误/
> 符号猜测当成底层 bug；不改审批与安全策略；不自动重启编辑器。
> 相关：[harness-devtools.lisp](../../code/chat/harness/harness-devtools.lisp)、
> [harness-tool-registration-platform.lisp](../../code/chat/harness/harness-tool-registration-platform.lisp)、
> [harness-mode-prompt.lisp](../../code/chat/harness/harness-mode-prompt.lisp)、
> [document-editor-commands.lisp](../../code/gui/clim-esa/document-editor-commands.lisp)、
> [editor-tools.lisp](../../code/gui/clim-esa/editor-tools.lisp)、
> [platform-command.lisp](../../code/gui/clim-esa/platform-command.lisp)、
> [platform-ui.lisp](../../code/gui/clim-esa/platform-ui.lisp)、
> [eikon/commands.lisp](../../code/eikon/commands.lisp)、
> [eikon-formula-commands.lisp](../../code/math/eikon-formula-commands.lisp)、
> [page-nodes.lisp](../../code/page/page-nodes.lisp)、
> [check-lisp-tool-errors.lisp](../../dev/probes/check-lisp-tool-errors.lisp)。

## 0. 一句话

**这轮 failed 不值得靠“让 agent 更聪明”来解释；先修 eikonal 自己给出的错误指引和缺失入口，
再把读超时/忙这类运行时失败变成可观测、可重试、可区分的结果。** 已知的确定性修复覆盖
`source-outline` 提示 17 条、页面块 8–10 条、命令可调用面与命令/按键发现约 10 条；读桥
超时/忙 45 条需要先测量再动；其余按符号/缓冲区/重启/会话分组处理。

## 1. 失败取证（2026-12-28 快照）

### 1.1 口径

- 数据源：`~/.eikonal.d/chats/`，eikonal 应用自己的聊天存档，`:BACKEND "harness"`；每个
  聊天的 `:BACKEND-SESSION` 指向 `~/.dsh/sessions/--home-crf---/session-*.jsonl.zstd` 中
  对应会话。这里统计的是 eikonal chat 侧的消息，不是 DSH 原始会话。
- failed 的定义：消息上的 `:ERROR-P T`（聊天 UI 把这类和 `:KIND :ERROR` 画成红色报错）。
- 取样：文件修改时间 ≥ 2026-12-24 的聊天文件，共 12 个；其中 1 个空会话。
- 总览：297 条 failed，其中工具报错 295 条、整回合 `:ERROR` 2 条；全部属于 assistant，
  没有用户消息被标 failed。11 个非空聊天全部至少有一条 failed。会话状态为 11 个 IDLE、
  1 个 RUNNING（`4007410086`）。
- 另：同一批聊天里还有 10 条 `:KIND :INTERRUPT`（“这一回合被打断了”）和 5 条
  `:KIND :QUESTION`；它们在 UI 里是黄色/蓝色，不计入 failed。
- 快照里的 12 个聊天文件、首条用户主题、消息数与 failed 数见 §1.3；消息下标和原始
  错误文本的本次明细保留在本机 scratch（不入库）。

### 1.2 按失败原因分类

| 次数 | 类别 |
|---:|---|
| 62 | 符号/包不存在或未导出 |
| 43 | 编辑器读取超时(5s/10s) |
| 29 | 工具参数schema校验失败 |
| 19 | 运行时编译/装载被拒 |
| 18 | 缓冲区未打开(BUFFER_NOT_FOUND) |
| 15 | 括号/字符串不平衡 |
| 14 | 文档op范围/版本错误 |
| 10 | 形式未造出对象/块 |
| 10 | old_string 不匹配 |
| 9 | Lisp读取/编译语法错误 |
| 7 | 通用函数/类不存在 |
| 7 | 形式(form)未找到 |
| 6 | 子代理/服务不可用 |
| 6 | 按键名解析失败 |
| 6 | 搜索路径不存在 |
| 4 | Lisp类型错误 |
| 4 | 命令执行失败(其他) |
| 4 | 文件读写失败 |
| 4 | 命令不存在 |
| 3 | 其他 |
| 3 | ripgrep正则错误 |
| 3 | 工具调用被中止 |
| 2 | 编辑器退出打断回合 |
| 2 | 命令未声明agent-callable |
| 2 | 源码patch定位失败 |
| 2 | 探针/审计文件不存在 |
| 2 | 编辑器正忙 |
| 1 | 工具调用中断(结果未知) |

### 1.3 逐聊天明细

| 聊天文件 | 首条用户消息/主题 | 开始 | 消息数 | failed | 主要失败类别 |
|---|---|---|---:|---:|---|
| 4007017785-0141958285-00000001-889894.sexp | `\texttt{main....}` 这里也转成 eikon 文档对象 | 12-23 20:29 | 901 | 17 | 编辑器读取超时×6；符号/包×2；Lisp类型错误×2 |
| 4007099074-0604553463-00000004-677012.sexp | 光标在 sec1 标题最右边时无法按 backspace，标题框光标进不去 | 12-24 19:04 | 5808 | 57 | 符号/包×16；运行时编译/装载被拒×6；Lisp读取/编译语法错误×5 |
| 4007154415-0034756128-00000001-890467.sexp | 插入目录 | 12-25 10:26 | 151 | 7 | 文档op范围/版本错误×4；编辑器读取超时×2；形式未造出对象/块×1 |
| 4007154689-0308481883-00000002-143073.sexp | 插入目录 | 12-25 10:31 | 3649 | 64 | 符号/包×14；编辑器读取超时×8；工具参数schema校验×7 |
| 4007182138-0142497681-00000001-667070.sexp | GMPS/第三张实时图数据是否更新 | 12-25 18:08 | 434 | 1 | 文件读写失败×1 |
| 4007186989-0022478417-00000001-563248.sexp | （空会话） | 12-25 19:29 | 0 | 0 | — |
| 4007183418-0111512691-00000001-667070.sexp | derivations.eikon：contour 点的符号约定 | 12-25 18:30 | 3432 | 44 | 符号/包×12；工具参数schema校验×7；括号/字符串不平衡×5 |
| 4007346727-0098800993-00000001-882704.sexp | 数学环境里 BS 会删前一个字符，要求审查更底层设计 | 12-27 15:52 | 2146 | 32 | 编辑器读取超时×6；符号/包×5；括号/字符串不平衡×4 |
| 4007365050-0073745553-00000001-327133.sexp | sec1 第二点哈密顿量分玻色和费米 | 12-27 20:57 | 1437 | 32 | 编辑器读取超时×10；符号/包×8；命令不存在×3 |
| 4007408320-0075408490-00000001-723474.sexp | derivations.eikon：直接写 H_S/H_bath/H_hyb 定义 | 12-28 08:58 | 283 | 9 | ripgrep正则×2；编辑器读取超时×2；形式未造出对象/块×1 |
| 4007407663-1448237229-00000004-584547.sexp | derivations.eikon：写 rho_S 和 rho_bath | 12-28 08:47 | 465 | 10 | 符号/包×4；编辑器正忙×2；形式未造出对象/块×1 |
| 4007410086-0118698063-00000001-085503.sexp | derivations.eikon：把 “,1. with” 分成两个小点 | 12-28 09:28 | 1373 | 24 | 文档op范围/版本错误×6；编辑器读取超时×3；形式未造出对象/块×3 |

### 1.4 已核对的代码事实

1. **`source-outline` 指引对象写错**：`lisp-source` 的 schema 只接受
   `replace-form/patch-form/repair-attempt/write-file/session-reset/session-replay`，
   但三处提示把 revision 的来源写成 `lisp-source {op:"source-outline", path:...}`：
   [harness-devtools.lisp:476](../../code/chat/harness/harness-devtools.lisp#L476)、
   [harness-devtools.lisp:527](../../code/chat/harness/harness-devtools.lisp#L527)、
   [harness-devtools.lisp:546](../../code/chat/harness/harness-devtools.lisp#L546)。
   真正带 `source-outline` 的是 `lisp-inspect`（op 映射见
   [harness-devtools.lisp:188](../../code/chat/harness/harness-devtools.lisp#L188)）。
   18 条 “`op` must be one of …” 中 17 条是 `lisp-source {op:"source-outline"}`；另 1 条是
   `edit` 工具的参数错误。
2. **上一次 `lisp-*` 工具修复自己引入了这个错误**：2026-12-24 的
   `abc562dc fix(harness): 三个 lisp-* 工具的可避免 error` 加上了上述提示；
   [check-lisp-tool-errors.lisp](../../dev/probes/check-lisp-tool-errors.lisp) 只断言文本里
   出现 `source-outline`，没有断言它是 `lisp-inspect` 的 op，所以放过了这个错。
   同一批 agent-facing 文案里还残留旧的合并工具名 `lisp-source-outline`
   （[harness-tool-registration-platform.lisp:484](../../code/chat/harness/harness-tool-registration-platform.lisp#L484)、
   [:503](../../code/chat/harness/harness-tool-registration-platform.lisp#L503)、
   [:517](../../code/chat/harness/harness-tool-registration-platform.lisp#L517)、
   [:558](../../code/chat/harness/harness-tool-registration-platform.lisp#L558)、
   [:1451](../../code/chat/harness/harness-tool-registration-platform.lisp#L1451)、
   [:2244](../../code/chat/harness/harness-tool-registration-platform.lisp#L2244) 与
   [harness-case-brief.lisp:118](../../code/chat/harness/harness-case-brief.lisp#L118)）。
3. **`page-set-node` 造不出页面块**：`page-node-from-source`
   ([document-editor-commands.lisp:577](../../code/gui/clim-esa/document-editor-commands.lisp#L577))
   只接受公式/引用对象和 `doc:block`；页面短名 `(block ...)` 求值成页面元素表（CONS），于是
   报“这个形式没有造出对象或块：CONS”。10 条此类错误中 8 条是
   `page-set-node` + `(block ...)`，另 1 条是 `make-text-run`，1 条是其他对象。已有的
   `document-node-from-page-element`
   ([page-nodes.lisp:66](../../code/page/page-nodes.lisp#L66)) 正好做页面元素 → 节点的转换。
   两个“插入目录”聊天中，`4007154415` 最终以“已撤回……没做成”结束，理由正是这条限制；
   `4007154689` 改用别的方式绕过后才继续。
4. **两条用户命令没声明 agent 可调用**：`eikon-insert-toc`
   ([commands.lisp:430](../../code/eikon/commands.lisp#L430)) 和 `eikon-insert-formula`
   ([eikon-formula-commands.lisp:29](../../code/math/eikon-formula-commands.lisp#L29)) 都没有
   `:agent-callable`，缺省 fail-closed
   （[platform.lisp:107-109](../../code/gui/clim-esa/platform.lisp#L107)）。实际聊天里各出现
   1 次 `COMMAND_NOT_AGENT_CALLABLE`。`eikonal` 的用户命令层值得整体审计，而不只补这两条。
5. **编辑器读取桥的超时/忙**：[editor-tools.lisp:296](../../code/gui/clim-esa/editor-tools.lisp#L296)
   最多等 5 秒，[editor-tools.lisp:336](../../code/gui/clim-esa/editor-tools.lisp#L336)
   同一 frame 同时只允许一个读请求，第二个直接“正忙”。43 条超时（5s 32、10s 11）+
   2 条“正忙”，10 个 crf 聊天全部出现过。目前从记录里看不出 frame 线程当时在跑什么。
6. **文档档 prompt 没给保存命令名**：[harness-mode-prompt.lisp:323](../../code/chat/harness/harness-mode-prompt.lisp#L323)
   只写 `Save with editor-act {op:"call-command"} (save)`。实际可被 agent 调用的保存入口是
   `save-buffer`（[files-commands.lisp:50](../../code/gui/clim-esa/files-commands.lisp#L50)，
   `:agent-callable :conditional`，树文档也走它）；`eikon-save`
   ([commands.lisp:936](../../code/eikon/commands.lisp#L936)) 没有 agent 元数据。聊天里 3 次
   `COMMAND_NOT_FOUND` 猜了 “Save document”/“document-editor-save”/“save-document”，另有
   1 次猜 “Backspace in document”。

## 2. 目标、非目标与验收口径

### 2.1 目标

1. **把错误提示修成真的**：报错里出现的工具名、op、下一步命令必须真的存在；已合并的旧
   名字不能继续出现在 agent-facing 文案里。
2. **把缺失入口补成正式入口**：页面块经 `page-set-node` 可插入；安全的用户命令可按现有
   元数据约定被 agent 调用，或给出明确替代路径。
3. **让运行时失败可区分、可重试、可观测**：读超时/忙先有 frame 线程耗时证据；忙请求
   能排队或返回可重试结果；`RESTART_REQUIRED` 和真失败分开。
4. **降低试错成本**：未导出符号、未打开缓冲区、错误命令名/按键名的报错给出下一步。
5. **不破坏既有语义**：审批仍 fail-closed，文档事务/撤销/焦点/标签行为不变，不自动重启。

### 2.2 非目标 / 不做

- 不改页面内容（`derivations.eikon` 等）；不在本任务里修具体排版/公式问题。
- 不改写 DSH/harness 本体；不新增模型、不调整模型提示的总体人格/行为。
- 不把 agent 自己写坏括号、猜符号、读旧文本的行为都当成 eikonal bug；优先改工具反馈。
- 不为“消灭 failed 数字”而把错误改成静默成功或降低检查标准。
- 不做自动重启；重启仍按作者要求由用户确认/执行。

### 2.3 验收口径

- 每个切片都要有可复现探针（新探针名暂定），并在本页 §5 写清：改了哪些文件、跑了什么
  命令、数字、遗留。
- 涉及 UI/交互的改动要有离屏 frame 或真实窗口证据；纯层探针通过不等价于交互完成。
- 计数只用作方向性验证，且必须注明取样时间；RUNNING 聊天里的数字会变。
- 回归基线：`make test`、`make smoke`、`make doc-refs`（0 失败）和受影响分项探针。
- 对每个 P0 切片，新聊天的同类失败应从快照里归零或显著下降；读桥切片以“有 trace 证据 +
  忙不再直接失败”为出口，不以“调大 5 秒”为通过。

## 3. 设计口径

### 3.1 失败分类与处理原则

| 失败类型 | 例子 | 处理方向 |
|---|---|---|
| 工具文案/枚举不一致 | `source-outline` 指向 `lisp-source`；`editor-state` 的 pane 枚举与描述不符 | 直接改文案/枚举，补探针防回归 |
| 缺正式入口 | `page-set-node` 不接受页面 `block`；安全用户命令没标 agent-callable | 补转换/元数据；保留原安全边界 |
| 运行时/架构状态 | 读桥超时/正忙；顶层形式需重启；编辑器退出打断 | 先测量与分类，再排队/重试/独立结果 |
| 可发现性 | 未导出符号、未打开缓冲区、错误命令/按键名 | 预检 + 最近匹配/下一步提示，不猜 |
| agent 自身错误 | 括号不平衡、`old_string` 不匹配、读旧文本 | 改提示和工具反馈，不改文档模型 |

### 3.2 原则

1. **提示即契约**：工具报错/说明里的每个命令、op、路径、下一步，都必须能在当前 image
   里实际执行。
2. **正式入口优先于绕路**：能通过页面形式或命令表表达的文档能力，不要让 agent 用
   `lisp-eval` 或直接写盘绕。
3. **错误分级**：真失败（红）、需要重启（待处理）、正忙（可重试）、不适用（改用别的
   工具）要分开；不要把可恢复状态统一染成 error。
4. **先量后改**：读超时/忙在没有 frame 线程耗时证据前，不盲调超时数字。
5. **保持 fail-closed 与审批语义**；agent-callable 的开放必须逐条明确，不按“整个命令表
   都开放”处理。
6. **不自动重启**；需要重启的文件累积成清单，由用户决定何时重启。

### 3.3 不变量

- 文档事务、撤销分组、焦点/页面/标签行为不变；页面内容写入仍走既有 transaction。
- `:agent-callable` 缺省仍是 `:no`；安全策略、审批词表不变。
- 不改变 check-doc-refs、doc-refs、tool-surface 生成物与实际元数据的一致性要求。
- 不把 scratch 里的报告或本机聊天存档当作仓库依赖；任务页数字只作快照证据。

## 4. 实施切片与出口

一个切片完成后再开下一个；若需并行，先约定共享文件边界并在 §5 分开记账。默认顺序：
CF1.1 → CF1.2 → CF1.3 → CF1.4 → CF1.5 → CF1.6 → CF1.7 → CF1.8 → CF1.9；
其中 CF1.6/CF1.7 可与 CF1.4 并行（只读/独立文件），CF1.8/CF1.9 可后置。

| 切片 | 优先级 | 对应失败数（快照） | 范围 |
|---|---|---:|---|
| CF1.0 | — | — | 开工前基线复核（不写生产代码） |
| CF1.1 | P0 | 17 + 4 + 旧文案 | `source-outline` 提示与 `editor-state` pane 枚举一致 |
| CF1.2 | P0 | 8–10 | `page-set-node` 接受页面块 |
| CF1.3 | P0 | 2 + 4 + 6 | 命令可调用面、保存命令名、命令/按键发现 |
| CF1.4 | P0 | 43 + 2 | 编辑器读取桥观测、排队/重试 |
| CF1.5 | P1 | 62 + 7 | 符号/包预检与稳定入口 |
| CF1.6 | P1 | 18 | 缓冲区未打开的可执行提示 |
| CF1.7 | P1 | 19 | `RESTART_REQUIRED` 独立结果与待重启清单 |
| CF1.8 | P1 | 2 + 1 + 3 | 编辑器退出/工具中断后的会话持久性 |
| CF1.9 | P1 | 6 | 子代理/服务能力预检 |

### CF1.0 开工前基线复核

- 用与 §1 同一口径重算：文件修改时间 ≥ 2026-12-24、消息 `:ERROR-P T`、按原因归类、
  记录消息下标与时间。
- 复核时标出仍在 RUNNING 的聊天；不要把两次快照的差异当成回归或进展。
- 本次取证脚本和 `errors.tsv` 在本机 scratch，不入库；是否长期保留一个
  `dev/tools/chat-failure-report.py` 可在开工时由作者决定，先不建新工具。
- 出口：复述本页 §1 的数字，注明新的快照时间；若某类已被其他改动修掉，先更新本页再开
  对应切片。

### CF1.1 `source-outline` 指引与 schema 一致性（P0）

**改动点**

- 把 [harness-devtools.lisp:476](../../code/chat/harness/harness-devtools.lisp#L476)、
  [:527](../../code/chat/harness/harness-devtools.lisp#L527)、
  [:546](../../code/chat/harness/harness-devtools.lisp#L546) 的
  `lisp-source {op:"source-outline", path:...}` 全部改为
  `lisp-inspect {op:"source-outline", path:...}`，并顺手检查同文件与
  [harness-tool-registration-platform.lisp](../../code/chat/harness/harness-tool-registration-platform.lisp)、
  [harness-case-brief.lisp](../../code/chat/harness/harness-case-brief.lisp) 中 agent
  可见的旧合并工具名 `lisp-source-outline`；内部函数名/旧 op 表键不含用户可见文案时不强改。
- 更新 [check-lisp-tool-errors.lisp](../../dev/probes/check-lisp-tool-errors.lisp)：
  现有断言只搜索 `source-outline`，改成明确断言 `lisp-inspect` 且不出现
  `lisp-source {op:"source-outline"`；再加一条 schema/说明一致性断言，防止下次合并工具时
  再写错对象。
- `editor-state` 的 pane 描述写“transcript, input or editor (default all panes)”，但
  [harness-tool-registration-platform.lisp:693](../../code/chat/harness/harness-tool-registration-platform.lisp#L693)
  的枚举只有这三个；4 条失败来自 agent 传 `pane:"all"/"current"`。参照
  `editor-records` 的枚举，补 `all`/`current` 并映射到现有的“全部/当前”语义，或把描述
  改成精确的禁止项并给出可用值。建议接受这两个值：它们和 `editor-records` 一致，也更符合
  “default all panes”的描述。
- 检查同一批 schema 报错里的 `edit` 工具参数错误（1 条），确保 `edit` 与 `lisp-source`
  的参数说明不互相混用。

**验证 / 出口**

- `check-lisp-tool-errors.lisp` 通过；`check-tool-surface.lisp` 与
  `make doc-refs` 不因生成物/说明改动失败。
- `lisp-inspect {op:"source-outline"}` 在同一 image 中返回可写 revision；`lisp-source`
  缺 revision 的报错指向 `lisp-inspect`。
- 新聊天中 `invalid arguments: "op" must be one of` 的 source-outline 项归零，`pane`
  all/current 项归零（用同一统计口径验证）。

### CF1.2 `page-set-node` 接受页面块（P0）

**改动点**

- 在 [document-editor-commands.lisp:577](../../code/gui/clim-esa/document-editor-commands.lisp#L577)
  的 `page-node-from-source` 里，页面形式求值后如果是块页面元素（或可经
  `document-node-from-page-element` 得到的 `doc:block`），转换成 document 节点再走现有
  `:insert-block` 路径；文本节点仍按现有命令说明拒绝，并给更明确的“改文字用文本编辑/
  用 text op”提示。不要改变公式/引用对象的既有包裹逻辑。
- 保留 `page-node-from-source` 的 provider 白名单/占位对象拒绝；不把任意页面元素都当作
  可插入节点，只补块这一类。
- 相关错误文案统一指向 `eikonal.page:document-node-from-page-element` 或页面短名
  `(block ...)`，避免把“页面块求值成 CONS”本身当成非法形式。

**验证 / 出口**

- 新探针（暂名 `check-chat-page-set-node`）：在离屏 frame 中对一个新页面用
  `page-set-node` 插入 `(block :list-item (list "x"))`、heading、嵌套块；验证节点类型、
  撤销一条、内容正确、formula/citation/text-run 的原有边界不变。父提交上应红、HEAD 绿。
- 两个“插入目录”场景至少覆盖一次 agent 入口：插入一个含 `:toc` 或 heading 的块不再
  因 `page-node-from-source` 返回 CONS 失败。
- 新聊天中 `这个形式没有造出对象或块：CONS` 里由 `(block ...)` 引起的项归零；`make test`
  / `make smoke` 不新增失败。

### CF1.3 命令可调用面与命令/按键发现（P0）

**改动点**

- 审计 [commands.lisp](../../code/eikon/commands.lisp) 和
  [eikon-formula-commands.lisp](../../code/math/eikon-formula-commands.lisp) 里的
  `define-user-command`：按 `platform.lisp:107-109` 的 fail-closed 规则，为安全的文档命令
  补 `:agent-callable :yes`/`:conditional` 及对应 `:safety`/`:approval`/`:undo-group`。
  建议先开放 `eikon-insert-toc`；`eikon-insert-formula` 是交互输入命令，若不放行，则让
  `COMMAND_NOT_AGENT_CALLABLE` 直接提示用 `page-set-node` 或明确的人工操作路径。每条
  开放都要作者确认审批策略。
- 文档档 prompt（[harness-mode-prompt.lisp:323](../../code/chat/harness/harness-mode-prompt.lisp#L323)）
  把 `(save)` 改成实际可调用的命令名 `save-buffer`（条件：当前页面有文件），并把
  `eikon-insert-toc` 的可用性/替代写清楚；不要只写“save”让 agent 猜。
- `COMMAND_NOT_FOUND`（[platform-command.lisp:135](../../code/gui/clim-esa/platform-command.lisp#L135)）
  增加最近匹配/可用命令名提示（例如从当前命令表/帮助系统取相似项）；`Unknown key`
  （[platform-ui.lisp:910](../../code/gui/clim-esa/platform-ui.lisp#L910)）至少接受
  `bs`→`backspace`、`ret`→`return` 等常用别名，并把合法名字写进报错；`C-/`、`M-<`
  这类符号键给出等价写法，不静默吞掉。
- 顺手确认保存路径：`save-buffer` 在 `.eikon`/`.md` 树文档上走
  `com-document-editor-save`；若作者希望有独立 `eikon-save` 的 agent 入口，再单独开放，
  不在本切片里扩大权限。

**验证 / 出口**

- 元数据探针（暂名 `check-chat-command-callable`）：逐个检查新增的 `:agent-callable`
  值与审批策略；`eikon-insert-toc` 在离屏 frame 中可被 `editor-act call-command` 调用并
  实际生成目录声明块；`eikon-insert-formula` 若保持不可调用，报错里有替代路径。
- 错误命令/按键探针：`COMMAND_NOT_FOUND` 带最近匹配；`BS`/`RET` 别名可用；
  `C-slash` 等已有命名键可用并向 agent 提示。
- prompt 相关探针/审计检查 `save-buffer` 文案与真实命令表一致；`make test`、`make smoke`
  通过；新聊天中保存命令名和按键名失败归零。

### CF1.4 编辑器读取桥的超时/忙（P0）

**先测量**

- 在 `editor-call-on-frame`、`wait-for-editor-read` 和 `com-editor-bridge-read`/
  frame 命令循环入口加耗时记录：请求发起、进入 frame 线程、thunk 开始/结束、等待时长、
  超时/取消、当时正在执行的 frame 命令（至少能回答“超时时 frame 线程在干什么”）。
- 采样一段真实聊天/真实窗口操作，汇总 43 次超时（5s 32、10s 11）和 2 次“正忙”对应的
  操作类型；若 frame 线程通常被长命令、渲染或加载占住，记录具体命令/阶段。
- 先不改 5 秒阈值；如果最终必须调，需有测量依据并同时给出可重试语义。

**改动点（按 trace 结果选一项或多项）**

- 读请求从“单槽拒绝”改为排队/合并：`%claim-editor-read` 的第二个请求不再立即报“正忙”，
  而是排队或复用可共享快照；读/写 pending 仍分开，保持 [editor-tools.lisp](../../code/gui/clim-esa/editor-tools.lisp)
  现有 B4 取消协议，不能把已超时调用方的 pending 清掉。
- 对只读查询优先使用已有快照/缓存，减少对 frame 命令循环的往返；对长命令，在其边界主动
  让读请求执行，或把读取拆到不持锁的路径。
- 超时/忙的错误改为结构化、可重试的 `BUSY`（带已等待时间/建议重试间隔），而不是和
  不可恢复的错误混在一起；上层可据此重试，不必让 agent 把一次可恢复等待当成失败。

**验证 / 出口**

- trace 证据能指出至少一个具体阻塞来源（命令/阶段），否则不进入“调超时”式修复。
- 新探针（暂名 `check-editor-bridge-read`）：连续两个读请求、一个长命令期间的读请求、
  超时取消与后来者不被误清理；离屏 frame 可复现；真实窗口再做一次手试。
- 读请求等待时间 p95/超时次数对比 trace 前基线；工作面上“编辑器正忙”归零，超时显著
  下降；`check-chat-*`/editor 相关探针与 `make test` 通过。

### CF1.5 符号/包预检与可发现性（P1）

**问题**：62 条符号/包错误是最大的单项，其中 `SESSION-DOCUMENT` 在
`EIKONAL.EDITOR.BASE` 未导出 8 次；另有 `COLOR-RED`、`VIEW-STATE-CARET`、`CLIM`/`DOC`/
`SB-SPROF`/`TEX` 等包不存在。多数是 agent 直接猜内部符号，但工具可以让失败更快变成
下一个正确动作。

**改动点**

- 在 `lisp-eval`/`lisp-inspect`（或 dispatcher 的统一入口）对“包不存在/符号未导出/
  函数不存在”做预检，报错给出最近导出符号、所属包、`lisp-inspect {op:"apropos"}` 或
  `lisp-inspect {op:"describe"}` 的建议；不要自动执行任意符号。
- 对确认属于稳定入口的符号（先审 `SESSION-DOCUMENT`）决定导出或提供窄的公共 API；
  不要为了少报错把整套内部符号导成 API。若选择只给提示，就写清“未导出是设计而不是
  笔误”。
- prompt/工具说明提醒不要猜内部符号；优先 `lisp-inspect`/`apropos` 再写。
- 把 `There is no applicable method`/`There is no class named`（7 条）也归到同族的错误
  提示：给出方法/类的现有候选或检查路径。

**验证 / 出口**

- 预检探针（暂名 `check-chat-symbol-lookup`）：未导出符号、错包名、错类名、错方法名均
  返回带下一步的错误；不复现新的副作用。
- 新聊天里 `SESSION-DOCUMENT` 未导出失败归零；导出/窄 API 的选择与审批记录在 §5；`make
  test`/`make smoke` 不新增失败。

### CF1.6 缓冲区未打开（P1）

**问题**：18 条 `BUFFER_NOT_FOUND: 没有打开的缓冲区，找不到文件："..."` 来自对未打开
源码文件直接发起文本/文档 op；agent 往往应以 `lisp-source`/`lisp-inspect` 走源码路径。

**改动点**

- 至少把错误改成可执行：说明“该文件未在当前 frame 的标签/缓冲区中打开”，给出打开
  命令/路径或改用 `lisp-source`（对源码编辑）的下一步。
- 自动打开作为可选策略（例如只读打开/在当前 tag 中打开），需作者确认；默认先只改提示，
  避免 agent 的无意操作改变用户的标签页/焦点。

**验证 / 出口**

- 探针（暂名 `check-chat-buffer-not-found`）验证提示含下一步；若加自动打开，验证不会
  在非预期时机改变当前页、不会绕过审批。
- 新聊天里同类失败的可执行提示覆盖率为 100%，自动打开若做则单独记录数字。

### CF1.7 `RESTART_REQUIRED` 与待重启清单（P1）

**问题**：19 条运行时编译/装载被拒中，11 条是“文件级装载不安全，需要重启”（顶层
`DEFSTRUCT`/`DEFINE-CONDITION`/`REGISTER-...`/`DEFINE-USER-COMMAND` 等），其余为路径
限制/找不到文件/无包/只接受 DEFUN 等。后者是真失败；前者是“写入已发生，但当前 image
要重启才能加载”。

**改动点**

- 在 lisp-source/eval/load 的结果中区分“写入成功 + 需要重启”与真实拒绝：给出结构化的
  `RESTART_REQUIRED`、受影响文件清单、尚待执行的验证，并把 UI 状态从红色失败改为待处理
  提示（是否非红需保持“不能隐藏真失败”的原则）。
- 不自动重启；提供查看待重启清单/明确的重启入口，让用户决定。与作者既有偏好一致。
- 增加批量/等待机制，避免每个顶层形式逐次失败；同一文件多次结构改动只记一次待重启。

**验证 / 出口**

- 探针（暂名 `check-chat-restart-required`）：对一个含顶层 `DEFSTRUCT` 的文件写入，
  返回 `RESTART_REQUIRED` 而非 `RUNTIME_COMPILE_REFUSED`；真路径限制仍为失败；清单去重。
- 新聊天里“文件级装载不安全”不再作为 error-p；`make test` 不把需要重启的场景误判为
  通过。

### CF1.8 会话持久性（P1，后置）

**问题**：2 条 `:ERROR “上一次回合在编辑器退出时被打断，没有跑完。”`、1 条“工具调用被
记录但结果未落盘，结果未知”、3 条 `tool call aborted`。编辑器退出/中断时，回合与工具
结果的状态不完整。

**改动点**

- 审视工具调用的结果落盘时机：有副作用的工具在副作用完成后尽快写结果；至少给“未知
  结果”一个可核验的幂等检查提示/重试语义，避免 agent 盲重试写操作。
- 编辑器退出/回合取消时把状态标成可恢复/已取消，清理、报告与重开后的恢复路径一致；
  不把退出误当成普通失败。
- 不做自动重启；不引入后台常驻进程。

**验证 / 出口**

- 探针（暂名 `check-chat-turn-durability`）模拟编辑器退出/取消，检查结果持久化状态、
  幂等提示与恢复后的消息顺序；真实窗口做一次中断手试。
- 新聊天里“结果未知”条目的处理有明确记录；不新增未处理的中断。

### CF1.9 子代理/服务能力预检（P1，后置）

**问题**：6 条 `continuable subagents require the agents service`、
`child mode needs :system and :suite`、`EIKONAL.HARNESS.NATIVE.AGENT::%FACTORY` 无适用
方法。调用前没有暴露能力要求。

**改动点**

- 在 harness 工具/模式发现或执行前做能力预检，把“需要 agents service/子代理能力”的
  事实写进 schema 说明或直接拒绝并给出可用替代；不要把没有服务的环境当成普通执行错误。
- 若这是当前产品本就不支持的能力，至少在 prompt/工具面明确不可用，减少 agent 尝试。

**验证 / 出口**

- 探针（暂名 `check-chat-service-preflight`）在没有 agents service 的环境验证报错可
  预期、含下一步；在有服务的环境不阻止合法调用。
- 新聊天里这 6 条不再以裸 error 出现；能力边界写入任务页 §5。

## 5. 实现记录

2026-12-28 开工并完成 CF1.0、CF1.1；其余切片待做。

CF1.0（2026-12-28）
- 文件/提交：无生产代码改动。
- 命令与结果：用与 §1 相同口径（文件 mtime ≥ 2026-12-24、消息 `:ERROR-P T`）在
  2026-12-28 12:19 重新采样。
- 聊天失败计数：14 个聊天文件，13 个非空；failed 333 条（工具报错 329、整回合
  `:ERROR` 4）。主要类别：符号/包 64、读超时 48、schema 31、运行时装载被拒 19、
  缓冲区未打开 18、文档 op 17、括号 17、Lisp 语法 14。schema 的 31 条中
  `lisp-source {op:"source-outline"` 20 条、`editor-state pane` 4 条。
- 遗留/风险：最后一个聊天 `4007410086` 仍为 RUNNING；样本从 §1 的 297 增到 333，
  只作方向性基线，不当回归。`make test` 388/0；`check-lisp-tool-errors` 基线 10/0。

CF1.1（2026-12-28）
- 文件/提交：提交 `46e5a608`。修改 `harness-devtools.lisp`（revision 说明与缺参提示）、
  `harness-tool-registration-platform.lisp`（source-form/replace/patch/repair 的
  revision 说明；`editor-state` pane 接受 all/current，all 等价于缺省）、
  `harness-case-brief.lisp`、`eval-agent.lisp`（旧合并工具名改指向
  `lisp-inspect {op:"source-outline"}`）。
- 命令与结果：`check-lisp-tool-errors` 16/0（新增 schema/文案一致性、pane all/current
  映射断言）；`make doc-refs` 0 失败；`check-tool-surface` 39/0。
- 聊天失败计数：实现后尚未产生新聊天；目标两类（20 + 4）待下一次快照验证。
- 遗留/风险：`lisp-source-outline` 作为内部 query/函数名保留，仅清理 agent-facing
  文案。

CF1.2（2026-12-28）
- 文件/提交：`384d3e03`。`document-editor-commands.lisp` 的
  `page-node-from-source` 先认块页面元素，经
  `eikonal.page:document-node-from-page-element` 转为 `doc:block`；文本（字符串或
  text-run）给出用 `editor-act {op:"edit"}` 的下一步，其他值提示页面块写法与转换入口。
  同时修正 `page-value-of-package-class-p` 在包未加载时 `find-symbol` 直接报
  PACKAGE-DOES-NOT-EXIST 的问题（否则没有 ebib 时块页也走不到新分支）。
- 命令与结果：新探针 `check-chat-page-set-node` 10/0（直接转换 list-item/heading/嵌套块、
  公式仍 inline-object、文本拒绝且给下一步；离屏 frame 里通过
  `platform-call-command` → `page-set-node` 插入 list-item、一次 undo 撤回、再插入
  heading/嵌套块）；`make test` 388/0、`make smoke` 25/0。
- 聊天失败计数：实现后尚未产生新聊天；目标 `(block ...)` 的 CONS 项待下一次快照验证。
- 遗留/风险：citation 分支受缺少 ebib 包影响的崩溃已由同一 helper 修复，但本探针未加载
  ebib 测试 citation 对象本身。

CF1.3（2026-12-28）
- 文件/提交：`ef0f855a`。`eikon/commands.lisp` 给 `eikon-insert-toc` 登记
  `:safety :write :approval :never :undo-group t :agent-callable :yes`（按本页建议值；
  审批策略仍请作者复核）；`eikon-formula-commands.lisp` 给交互式
  `eikon-insert-formula` 显式登记 `:agent-callable :no`。`harness-mode-prompt.lisp`
  的两个路由段把 `(save)` 改成 `save-buffer`（条件：当前页有文件），文档档加入
  `eikon-insert-toc`。`platform-command.lisp` 的 COMMAND_NOT_FOUND 从可调用命令的
  用户/M-x 名里给出最近匹配（save-document → reload-document, save-buffer）和
  editor/input 下一步；不可调用错误给替代路径（formula → page-set-node，
  save → save-buffer）。`platform-ui.lisp` 支持 BS→backspace、RET→return、
  C-/→control+slash、M-<→meta+shift+comma 等别名；Unknown key 列出合法键名。
- 命令与结果：新探针 `check-chat-command-callable` 17/0（元数据、prompt、命令错误、
  按键别名、离屏 frame 中 call-command eikon-insert-toc 插入 :toc 并 undo 撤回）；
  `make test` 388/0、`make smoke` 25/0、`check-command-metadata` 6/0。
- 聊天失败计数：实现后尚未产生新聊天；保存名（4 条）、命令未找到与按键名（6 条）
  待下一次快照验证。
- 遗留/风险：本次只开放了 `eikon-insert-toc`；`eikon-save`/`eikon-save-as` 仍保持
  fail-closed，保存 prompt 走 `save-buffer`。`:approval :never` 是任务页建议值，作者
  若要改为 `:ask` 应单独确认。

CF1.4（2026-12-28）
- 文件/提交：`0e4d255c`。`gui-layout.lisp` 增读请求 FIFO、读桥事件环、当前 frame
  命令/开始时间槽；`editor-tools.lisp` 的读请求不再第二个直接报“编辑器正忙”，而是入队，
  头部完成后晋升队列，超时只摘掉自己；读超时改为结构化
  `PLATFORM_BUSY`（`editor-edit-error`，含已等待秒数、frame 当前命令、建议 2 秒后重试），
  `editor-call-on-frame`/`%run-pending-editor-read`/等待/超时记录请求、入 frame、thunk
  开始/结束、耗时与当时命令；`gui-commands.lisp` 在命令边界维护当前命令；debug-report
  增加 `:editor-bridge` 事件。B4 取消闸门保持，`check-editor-handoff` 修正到实际
  `EIKONAL.EDITOR.PLATFORM` 包（探针 4/0）。
- 命令与结果：新探针 `check-editor-bridge-read` 13/0。合成证据：长命令
  `COM-PROBE-SLEEP` 占住 frame 时，第二/第三个读请求入队深度 2 而不报 BUSY；超时事件
  `:frame-command EIKONAL.EDITOR.BASE::COM-PROBE-SLEEP :waited 0.060003`，随后请求正常
  完成；`check-chooser-migration` 18/0、`make test` 388/0、`make smoke` 25/0。
- 聊天失败计数：2026-12-28 开工前快照为 48 次读超时（5s/10s）+ 2 次“编辑器正忙”。
  实现后尚未产生新聊天；这类失败待下一次快照验证。
- 遗留/风险：工作面没有运行中的真实窗口，无法在真实聊天里采一段 frame trace；本次
  用了离屏 frame + 具名长命令的等时合成证据，证明队列/超时结构本身。5 秒阈值没有
  调整，真实阻塞来源仍需下次活窗口采样；没有实时 trace 前不能把超时根因归到某个命令。
  `COM-EDITOR-BRIDGE-READ` 与读写 pending 仍分开，编辑的 PLATFORM_BUSY 语义未变。

CF1.5（2026-12-28）
- 文件/提交：`c58dffdf`。新增 `eval-diagnostics.lisp`（ASDF 中在 `eval` 前加载），
  对 reader 包错误从 condition 槽读取包/符号名，不解析/不求值猜测：
  - 错包：列相近已加载包（CLIM → EIKONAL.CLIM）和 `lisp-inspect` 下一步；
  - 未导出符号：说明是内部符号，列已加载包里的同名导出（
    SESSION-DOCUMENT → EIKONAL.BASE:SESSION-DOCUMENT），再给 describe/apropos；
  - 缺失符号：列该包最近的导出符号和 describe/apropos；
  - 未定义函数、无适用方法、缺失类也追加 `lisp-inspect` 的 apropos/methods 下一步。
  `%eval-condition-plist` 把建议接到 condition message；lisp-eval/lisp-inspect 工具
  说明与两条路由 prompt 提醒先查公开面。**没有新增导出 SESSION-DOCUMENT**：它已经
  在稳定包 EIKONAL.BASE 导出，失败是猜错了 EIKONAL.EDITOR.BASE 包；按建议选择“只加
  提示、不扩大 API”。
- 命令与结果：新探针 `check-chat-symbol-lookup` 8/0（会话 SESSION-DOCUMENT 内部包、
  CLIM 错包、缺失符号、未定义函数、缺失类、无适用方法；失败形式里的前置 setf 未执行；
  正常 eval 仍返回 3）；`make test` 388/0、`make smoke` 25/0、
  `check-lisp-tool-errors` 16/0。
- 聊天失败计数：实现后尚未产生新聊天；快照里的 64 条符号/包失败待验证，
  SESSION-DOCUMENT 的 8 条应落到“包名猜错，正确导出在 EIKONAL.BASE”的提示。
- 遗留/风险：lisp-inspect 的 describe 空结果路径尚未单独接入同一提示（本次走
  lisp-eval 的 condition 路径）；方法错误目前给下一步但不猜方法签名。

CF1.6（2026-12-28）
- 文件/提交：`20318a5b`。取证发现 18 条 `BUFFER_NOT_FOUND: 没有打开的缓冲区，找不到文件`
  实际是 `lisp-inspect source-form`/`read-file` 收到 `code/...` 项目相对路径时只按进程
  cwd 找，而窗口 cwd 在仓库上一级。`%source-designator-path` 先试 cwd，再回落
  eikonal 仓库根和会话工作区根；`read-file` 共用该解析。真正缺失时错误改为说明已试哪些
  根、检查路径、源码走 lisp-inspect/lisp-source 或让用户 C-x C-f 打开；editor 未打开
  目标与 harness 读缓冲错误也补了 `editor {op:\"buffers\"}` / lisp-inspect 下一步。
  没有自动打开标签页，避免改变用户焦点和标签。
- 命令与结果：新探针 `check-chat-buffer-not-found` 4/0（cwd 在工作区根时 source-outline
  和 read-file 都回落 eikonal 根；真正缺失的错误含下一步）；`make test` 388/0、
  `make smoke` 25/0。
- 聊天失败计数：实现后尚未产生新聊天；18 条同类失败待下一次快照验证。
- 遗留/风险：没有自动打开；如果用户明确希望 agent 只读打开源码到新标签，需另开切片并
  确认标签/焦点策略。

CF1.7（2026-12-28）
- 文件/提交：`7ea57960`。`harness-tool-registration-platform.lisp` 把
  `lisp-load-file` 捕获的 `LOAD-RESTART-REQUIRED` 渲染为
  `RESTART_REQUIRED`（工具结果成功，不再是红色装载失败）：含受影响文件、pending 文件
  清单、待验证项、禁止继续验证该结构定义和重启后的下一步；`lisp-source`
  replace-form/write-file 的 `:restart-required` 文案复用同一渲染。`eval-agent.lisp`
  在 source save/load 结果中带入 restart condition 与 pending 快照。
  顺带修复 headless 工具读不到平台查询的问题：`%platform-query-without-bridge` 先前
  只在 `EIKONAL.EDITOR.BASE` 找 `PLATFORM-QUERY`（实际在
  `EIKONAL.EDITOR.PLATFORM`），导致没有 editor bridge 的探针/会话报“没有平台查询”。
- 命令与结果：新探针 `check-chat-restart-required` 14/0。lisp-load-file 加载含顶层
  `DEFSTRUCT` 的文件返回 RESTART_REQUIRED（不是 RUNTIME_COMPILE_REFUSED），
  文件前的 defun 没装入，pending-restart 记下文件与冷启动验证；同文件重复装载 target
  仍 1 项；缺失文件仍失败。离屏 frame 中 `lisp-source replace-form` 写入/保存含
  `DEFSTRUCT` 的文本返回 `:load-status :restart-required`，盘上有新文本、image 没装，
  渲染为 RESTART_REQUIRED。`make test` 388/0、`make smoke` 25/0、
  `check-image-semantics` 14/0。
- 聊天失败计数：2026-12-28 快照里 19 条运行时装载拒绝中的 11 条文件级不安全
  （以及 14 条文档 op 之外的相关红色结果）待下一次快照验证。
- 遗留/风险：历史 condition report（socket/旧探针）仍是
  `RUNTIME_COMPILE_REFUSED`；agent 工具结果改为 RESTART_REQUIRED，未改 socket 契约。
  只区分“写入已发生、当前 image 待重启”的确定路径；路径限制/找不到文件仍是真失败。
  没有自动重启，仍由用户决定。`lisp-load` 的 compile-load/系统装载不走文件级白名单
  的同类 pending 检测（本次未扩大）。

CF1.8（2026-12-28）
- 文件/提交：`025116ff`。新增 `chat-mark-turn-interrupted`：把重启/退出/线程丢失的
  running 回合统一转为 `:idle`，清理 live reasoning/answer/tool-wait/awaiting-user，
  追加一条 `:kind :interrupt`、`:error-p nil` 的说明（不再是红色 error），文本提醒
  “已落盘结果保留；无结果记录的工具操作先核验外部状态，只读/幂等才可重试，有副作用
  的写不要盲目重试”。`store.lisp` 的启动恢复、`backend.lisp` 的 `shutdown-chat`
  收尾、`chat-repair-stale-turns` 都走这一条路径；shutdown 在有限等待后把剩余
  running 回合标成 interrupt 并保存。
- 工具结果落盘：`session.lisp` 对已知有副作用的工具结果（editor-act/lisp-eval/
  lisp-load/lisp-source/bash/write/edit 等）在结果到达时立即 `chat-store-save`，
  不受 0.5s 节流；只读结果仍走原节流。harness 自身的
  “tool call was interrupted after it was recorded, but no result was durably
  recorded” 消息已带“只读/幂等才可重试、副作用先核验外部状态”的指引（本次核对，不改）。
- 命令与结果：新探针 `check-chat-turn-durability` 8/0（恢复 running 会话为
  interrupt 非 error、idle 状态幂等、只到 tool-call 时仍被节流挡住、editor-act
  结果到达即写盘、stale-turn 修复用 interrupt、shutdown 标 interrupt）；`make test`
  388/0、`make smoke` 25/0。
- 聊天失败计数：实现后尚未产生新聊天；2026-12-28 快照的 2 条编辑器退出
  `:ERROR` 与 1 条“结果未知”待验证。3 条 `tool call aborted` 是工具被恢复处理器主动
  中止，不等于落盘失败。
- 遗留/风险：刚有副作用的工具结果若在“工具执行完到结果消息形成”之间被强杀，仍无法
  落盘；这是 harness/进程边界，本次只在 Eikonal 收到结果后立即落盘。真实窗口退出
  手试未做。

CF1.9（2026-12-28）
- 文件/提交：`a259b719`。根因取证：标准树本身有 agents/agent-loop/sessions/
  persistence 等服务，但 Eikonal 追加的 `eikonal-subagent-runtime` 行没有 `:inject`，
  runtime 在 agents 服务挂载前构造，服务包里 agents/tools/jobs 为 NIL，于是 subagent
  在 continuation 或 agent factory 路径以裸 error 失败。给 runtime 行补齐
  `+delegation-runtime-injections+`（除未移植的 session-query 外，标准树提供的
  agents、agent-loop、sessions、tool-runtime、system-prompt、presets、permissions、
  sandbox、approval、attachments、working-directory、persistence、projection、jobs、
  settings、llm）。验证标准树 boot 后 `%FACTORY` 已注册、subagent runtime 有
  continuation manager。
- 能力预检：新增 `%delegation-capability-gate` / `%delegation-capability-problem`，
  在 `tools/pre-execute` 对 subagent/subagent-fork/workflow/workflow-plan/
  editor-verify-run 等委派工具检查 agents/agent-loop/subagents；服务缺失时在 dispatch
  前以 `SUBAGENT_UNAVAILABLE` 拒绝并给出 read/grep/glob、editor/lisp-inspect 替代，
  不再落到内部 continuation/factory 错误。`run-test` 的 child 模式在 description 和
  错误中写清必须同时给 :system/:suite，缺参改为 `TEST_TARGET_REQUIRED` 并指向
  `mode:"image"` 默认纯层套件；两条路由 prompt 也写清委派所需服务与缺参条件。
- 命令与结果：新探针 `check-chat-service-preflight` 10/0（注入表含 agents 与
  agent-loop；缺服务预检含下一步；真实 pre-execute 门在 dispatch 前拒绝；
  完整树服务存在、%FACTORY 已注册、continuation manager 已创建、真实 context 预检放行；
  run-test description/缺参错误都指向 image）；`make test` 388/0、`make smoke` 25/0、
  `check-mode-prompt` 65/0。
- 聊天失败计数：2026-12-28 快照里的 6 条待下一次快照验证；当前代码下标准树不再缺
  agents/agent-loop 服务。`session-query` 服务本身未移植，continuable 的冷恢复/部分
  管理操作若依赖它仍可能失败（本轮未扩大）。
- 遗留/风险：未改 harness 源码（只改 Eikonal 的 row 注入与 pre-execute 接入）；
  `run-test` child 缺参仍为结构化错误，未擅自回退到 image。真实模型调用 subagent
  未做（需要可用模型路由）。

CF1 整体验收（2026-12-28）
- CF1.0–CF1.9 全部实现，分片提交：`46e5a608`、`384d3e03`、`ef0f855a`、
  `0e4d255c`、`c58dffdf`、`20318a5b`、`7ea57960`、`025116ff`、`a259b719`。
  各片的探针与 `make test` 388/0、`make smoke` 25/0、`check-mode-prompt` 65/0、
  `check-image-semantics` 14/0、`check-lisp-tool-errors` 16/0 记录在 §5。
- 状态标为 completed（待效果确认）。尚未产生实现后的新聊天，因此 §1 的 297→CF1.0 的
  333 条只是方向性基线，不是回归；下一轮真实聊天快照验证 6 组目标失败的下降。
- 需要作者复核的两个边界：eikon-insert-toc 的 `:approval :never` 与真窗/真模型
  手试（读桥 trace、subagent、退出恢复）。

建议记录格式：

```text
CF1.x（YYYY-MM-DD）
- 文件/提交：
- 命令与结果：
- 聊天失败计数（快照时间）：
- 遗留/风险：
```

## 6. 风险与待作者确认

1. **基线会漂移**：`4007410086` 当时仍在运行；§1 的 297 条是 2026-12-28 10:29 快照，不是
   固定目标。开工前按 CF1.0 重新采样，且不要用样本数变化判断某个切片是否有效。
2. **读超时的根因未知**：45 条只是症状。应先加 trace；若 trace 指向长命令/渲染/加载，
   可能要跨到 [gui-frame.lisp](../../code/gui/clim-esa/gui-frame.lisp)/命令循环改，任务页
   应据实扩展文件边界，不要仅增大 5 秒。
3. **agent-callable 的开放范围（部分已决，审批策略仍待作者确认）**：已按 §5 CF1.3
   实现——开放 `eikon-insert-toc`；交互式 `eikon-insert-formula` 保持不可调用；
   `eikon-save`/`eikon-save-as` 保持 fail-closed，保存 prompt 走 `save-buffer`。
   仍待作者确认：`eikon-insert-toc` 的审批策略是 `:never` 还是 `:ask`；若以后要开放
   `eikon-insert-formula` 或 `eikon-save`/`eikon-save-as`，逐条另行确认。缺省仍
   fail-closed。
4. **导出稳定符号还是只加提示（已决）**：CF1.5 选择只加提示、不扩大 API；没有新增
   导出 `SESSION-DOCUMENT`（它已在 `EIKONAL.BASE` 导出，失败是猜错包），见 §5
   CF1.5。
5. **自动打开缓冲区**：CF1.6 已按默认选择只改提示、不自动打开（§5 CF1.6）；若以后
   要做只读打开，仍需确认是否新建 tag、是否只读、是否会抢焦点。
6. **`RESTART_REQUIRED` 非红显示的边界**：不能把真正的装载失败也一起降级为提示；只有
   “写入/结构改动已完成、只差重启加载”的确定路径才算，并保留待验证证据。
7. **不自动重启**：延续既往约定；若后续用户明确允许自动重启，再单独评审，不在 CF1
   默认行为里。

## 7. 证据与入口

- 本次聊天存档：`~/.eikonal.d/chats/`（2026-12-24 之后修改的 12 个文件；11 个非空）。
  统计口径：消息上的 `:ERROR-P T`；按 §1 的原因表归类。
- 本次逐条明细（消息下标、时间、类别、原文）保留在本机 scratch
  `.scratch/eikonal-chat-review/errors.tsv`，不入库；本页 §1 已记录快照总数与分布。
- 相关历史提交：`abc562dc fix(harness): 三个 lisp-* 工具的可避免 error`（2026-12-24）。
  它修了三类 error，也把 `source-outline` 的指引写到了 `lisp-source` 上；CF1.1 是该处
  的校正。
- 相关探针：[check-lisp-tool-errors.lisp](../../dev/probes/check-lisp-tool-errors.lisp)、
  [check-tool-surface.lisp](../../dev/probes/check-tool-surface.lisp)。
- 相关命令/测试入口：`make test`、`make smoke`、`make doc-refs`；具体探针名在实现时
  确定，按 §2.3 记录。
