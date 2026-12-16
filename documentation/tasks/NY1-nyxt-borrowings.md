# NY1 Nyxt 借鉴：prompt/source 与扩展模型

> 状态：`completed（待效果确认）`（2026-12-15；NY1.0–NY1.5 已落，NY1.6/1.7 评估后 dropped）。
> 复核：2026-12-15 按审查补入 prompt-session 状态归属、suggestion/chooser 契约、
> actions/marks 语义、NY1.3 现状、typed hooks 自动签名、模式依赖归属与文档/API 验收。
> 来源：作者 2026-12-15「nyxt是cl写的浏览器，里面是否有值得eikonal借鉴的内容」及随后的
> 「把规划写进 tasks」。
> 范围：只借 Nyxt 的交互与扩展模型；浏览器功能、Nyxt 的类层次/数据模型与 UI 技术栈
> 不搬。下面的切片是候选，按优先级开窗，不必全做。
> 参考（Nyxt）：[manual](https://nyxt-browser.com/documentation)、
> [prompt buffer 定制](https://nyxt-browser.com/article/prompt-buffer-customization.org)、
> [prompt-buffer.lisp](https://raw.githubusercontent.com/atlas-engineer/nyxt/master/source/prompt-buffer.lisp)、
> [mode.lisp](https://raw.githubusercontent.com/atlas-engineer/nyxt/master/source/mode.lisp)、
> [command.lisp](https://raw.githubusercontent.com/atlas-engineer/nyxt/master/source/command.lisp)、
> [nhooks](https://github.com/atlas-engineer/nhooks)、
> [auto-mode](https://nyxt-browser.com/article/auto-mode.org)、
> [5.1 release](https://nyxt-browser.com/article/release-5.1.0.org)。

## 0. 一句话

把 Nyxt 最值得借的两个对象写下来——**多 source 的 prompt 模型**（含 marks/actions、
多 source、命令参数）与**更明确的扩展点**（typed hooks、模式依赖）；先做 prompt/source，
其余按切片评估，auto-mode 是可选功能。

## 1. 现状（2026-12-15，代码事实）

### 1.1 eikonal 的选择/输入入口

| 入口 | 实现 | 已有 | 不在本任务第一波的东西 |
| :--- | :--- | :--- | :--- |
| M-x | [smex 浮层](../../code/smex/smex.lisp) | 命令表、最近使用/次数、前缀/子串/flex、独立 session 和浮层 | 没有公共 source/actions/marks 模型；不并入 chooser |
| 文本内补全 | [completion.lisp](../../code/base/completion.lisp) / [completion-sources.lisp](../../code/base/completion-sources.lisp) | completion-spec/session、async、annotation、documentation、exit、匹配风格 | 没有多 source/actions/marks；保持 completion-at-point 语义 |
| 列表选择 | [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp) / [chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp) | 共用卡片几何/条目 plist、筛选、键盘与指针、宿主 overlay | 来源/动作/标记仍在宿主和调用点；没有 source 层 |
| 文本字段/表单 | minibuffer read-line、ASK/accepting-values | 单字段、校验、表单 | 不是列表选择；不在本任务内 |
| 包菜单 | packages 菜单 | 行级 marks | marks 只局部；不是通用选择模型 |

命令参数读取现状（2026-12-15 复核）：M-x 已经通过
[`READ-COMMAND-ARGUMENTS`](../../code/gui/clim-esa/extended-command-read.lisp) 逐个读取
必填参数；键绑定命令走 CLIM command parser 提示；agent 的 `PLATFORM-CALL-COMMAND`
显式传参，缺参报 `COMMAND_ARGS_MISSING`。所以 NY1.3 不是从零加“缺参提示”，而是把参数
读取接到 source 模型，并保留现有入口语义。

扩展点方面：

- [hooks.lisp](../../code/mode/hooks.lisp)：有命名、文档、depth、buffer-local；
  **没有 handler 参数签名/类型检查、没有 once、没有组合策略**。
- 模式（[mode-system.md](../mode-system.md)、[mode-define.lisp](../../code/mode/mode-define.lisp)）：
  单例模式对象 + 每缓冲区 `mode-state`，按 priority 排序；
  **没有模式依赖/级联启停，也没有为模式自动生成 toggle 命令**。
- 文件类型（[extending.md](../extending.md)）：后缀、精确文件名、shebang、目录
  `.eikonal-modes` 等静态选择；**没有“记住用户在某项目/文件上手动开的模式”**。
- 命令（[command-layer.md](../command-layer.md)）：CLIM 命令 + 元数据，命令边界统一
  处理撤销/outcome；`define-buffer-command` 给 UI 入口注入 `(buffer ... :default ...)`；
  **没有 Nyxt 那种 funcallable generic-function command / 单条命令 advice**。

### 1.2 Nyxt 值得对照的机制

- prompt 的 source 是类：构造器、过滤流水线、对象属性列、actions、marks；一个 prompt
  可同时挂多个 source，并可加 composite source 汇总各 source 顶部结果；prompt buffer
  本身带 mode/keymap，可嵌套。见[定制文章](https://nyxt-browser.com/article/prompt-buffer-customization.org)与
  [prompt-buffer.lisp](https://raw.githubusercontent.com/atlas-engineer/nyxt/master/source/prompt-buffer.lisp)。
- `enable`/`disable` 用 cascade method combination；模式类定义时自动生成同名 toggler
  command；模式实例按 buffer 存。[mode.lisp](https://raw.githubusercontent.com/atlas-engineer/nyxt/master/source/mode.lisp)
- hooks 有类型签名；nhooks 有 `once-on` 和组合方式。
- auto-mode 按 URL 记住手动开关的 mode，规则含 included/excluded/exact。
- 5.1 起命令的 buffer/window/prompt/mode 上下文都显式传入。

## 2. 目标与非目标

### 目标

- 抽出一套**与视图无关**的 prompt/source 协议，先让 chooser 与后续入口（open anything、
  命令参数）共享；M-x/smex 与 completion 是否接入由 NY1.7 按 GM2 的既有结论重新评估。
  现有外观、键位和返回值语义先不变。
- 用多 source 做一条“open anything”类命令，验证模型不是只为单一列表设计。
- 把 hooks 的签名/once、模式的依赖/级联启停做成可选的小切片；auto-mode 先评估。
- 保持 eikonal 的不变量：一份命令注册；键盘/Lisp/agent 同一命令路径；document 是
  真相；显式设置与审计；探针不是门禁。

### 非目标

- 不实现 Nyxt 的浏览器功能（web buffer、下载、密码管理、URL 历史/会话等）。
- 不引入 Nyxt HTML/CEF prompt 实现；chooser-card 继续做卡片视图。
- 不照搬 per-buffer 模式实例 + 多重继承；保留 eikonal 的模式注册表/优先级/每缓冲 state。
- 不把 command 层改成泛型函数或引入通用 slot 配置（`define-configuration`）机制。
- 不替换 completion-at-point 或 smex 的默认交互；是否适配由 NY1.7 评估。
- 不新增门禁。

## 3. 设计

### 3.1 prompt/source（主线）

模型与视图分离：

- `prompt-source`：name/kind、constructor 或 fetcher（同步列表 / 异步
  `(input then)`）、过滤流水线（preprocess/filter/postprocess 或等价物）、
  suggestion attributes、actions、是否启用 marks。
- `suggestion`：任意值 + 稳定身份 + 显示属性列（键/值字符串）+ 过滤可用的
  score/match-data。显示契约要覆盖现有 chooser 条目 plist：`display-label` / `label`、
  `description`、`current-p`、`disabled-p`、`badge`、`chip`、`recommended`、`kind`、
  `chosen-p`；键/值属性列不能替代这些语义。
- `prompt-session`：sources、输入、当前 source/选中项、marks、历史、结果回调/通道；
  按 frame/overlay session 持有，不挂全局。现有的 smex session 已经证明这种归属可行。
- 状态归属：session 持有输入/query、过滤结果与 generation、选中身份、marks、历史、
  默认/当前 action 和结果通道；chooser-pane/picker 只持有光标位置、滚动、焦点/binding
  与命中；`disabled` 等条目语义属于 suggestion/条目数据，不是宿主策略。
- 视图：chooser-card 的条目模型与绘制不动；chooser-pane 改为消费 prompt-session，
  按键/焦点/滚动与重画仍由宿主负责。smex 浮层与补全浮层先不迁。
- 多 source：一个 prompt 按顺序列出多个 source；可选的 composite source 显示各 source
  顶部结果（Nyxt `set-url` 的用法）。source 可各自异步；复用
  [`eikonal.focus:async-session`](../../code/focus/picker.lisp) 的
  generation/token/pending/cancel，不另造一套；回调回到 frame 线程，关闭 prompt 要取消
  在途请求，单个 source 失败不影响其他 source；过滤时不能阻塞 frame。
- 未启用 marks 的 prompt：Enter 取当前项。启用 marks 的 prompt（现有 chooser 的
  multi-select）：Enter 取 marks；空 marks 保持现有 `choose-from-list` 返回空表的语义，
  不改成当前项；批量结果按 item 顺序（见 [GM2](GM2-chooser-consistency.md)）。marks 以
  稳定 identity（source + 值/键）保存，不能依赖 item index，筛选后保留；批量顺序按稳定的
  source/条目顺序，筛掉的条目不改变顺序。source 级 marks 开关在混合 source 下的
  Space/Enter 语义也要在 NY1.0 定死。
- actions：每个 source 可给 actions，调用方也可附加本次 invocation 的 action；action
  是已注册命令（或走同一命令执行路径的公共函数），保留 safety/approval/undo-group/
  outcome/agent 元数据。多于一个 action 时要有显式入口（键或子 prompt）列出 actions，
  并定义参数形态（当前项 / values 列表）、取消与出错表现；没有 actions 的旧调用点继续
  按返回值回调。
- 命令参数：交互入口缺参时可用 source 取；参数已显式给出（键绑定带参、Lisp、agent）
  时不弹。现有 M-x/键绑定已经会提示必填参数，NY1.3 的目标是把参数读取/补全接到
  prompt-session（明确迁移哪些 presentation type 与入口），不是重新实现提示；继续用
  现有命令表和元数据，不新开第二套命令注册表。
- 与 GM2 的边界：主题/包/debugger 已经通过 `choose-from-list` 走 chooser card。NY1.1
  若只替换 `choose-from-list` 内部实现，调用点保持 item plist；只有显式迁到 source API
  时才改 themes/packages/debugger 调用点并单独记账。M-x/smex 的独立评估不被 NY1.1
  强迁；GM2 已记录 smex 的高频重画/候选模型独立与补全候选 dropped，NY1.7 重开需给新
  证据。

### 3.2 typed hooks

在 `define-hook` 上记录 handler 参数签名：签名是参数描述列表，每项写参数名或
`(参数名 类型)`；`add-hook` 校验 handler 的 lambda-list（能拿到时），`run-hook` /
`run-hook-for-buffer` 校验实参个数与可选类型。`describe-hook` / `hook-summary-string`
输出签名与 handler 列表；`add-hook :once` 提供一次性 handler。保留 depth 与全局/局部
两层语义。不做 nhooks 的组合/并发模型，除非出现实际用例。

注意：hook handler 可以是函数对象、符号或闭包，签名不总能从运行期反射可靠取得；
设计上允许显式声明，校验不要为了形式完备收窄现有 handler 写法。

模式宏自动生成的钩子（`<mode>-hook`、`<mode>-leave-hook`、`<mode>-enable-hook`、
`<mode>-disable-hook`、`install-mode-keys-hook`）必须带着签名登记，签名由
[`define-mode`/`define-minor-mode`](../../code/mode/mode-define.lisp) 展开传入，否则
typed hooks 只覆盖手写钩子。现有钩子参数并不相同：模式 hook 是 `(buffer)`，leave hook
是 `(buffer old-mode)`，enable/disable hook 是 `(buffer)`，`install-mode-keys-hook`
是 `(mode)`；按实际调用点登记。只对显式声明签名的钩子校验，未声明签名的钩子/handler
放行；handler arity 不匹配在 `add-hook` 报错，实参类型/个数不匹配在 `run-hook` /
`run-hook-for-buffer` 报错；局部层 `T` 与两层运行语义不变。

### 3.3 模式依赖与级联

只做 minor/global-minor：依赖选项只在 `define-minor-mode`（含 global）上生效；
`define-mode` 收到依赖时应报错或明确留待另议，不能静默忽略。定义/注册时检测环；开启
先开依赖，关闭时反向清理依赖者。需要记录依赖是用户手动开启还是由谁自动带起：多个依赖者
共用时不因关闭一个而关掉仍被需要或被用户手动开启的依赖。生命周期错误仍交给现有
`*mode-error-reporter*`，不打断模式切换。priority 排序和每缓冲 state 不变；模式行、
`describe-mode` 与依赖关系自省同步。`:parent` 是定义继承/变量继承，不是运行时依赖，
两者不要混用。major 模式的依赖另议（它和文件类型选择、`.eikonal-modes`、codec 的关系
需要单独设计）。

每模式自动生成 toggle 命令默认不做：当前 M-x/命令表已经够用，先避免污染；要借的是
Nyxt 的“模式自己声明依赖/生命周期”能力。批量 enable/disable 可借 prompt 的 marks，作为
NY1.5 的后半段评估。

### 3.4 auto-mode（评估）

只写评估与最小设计：规则按本地路径/项目（git 根、目录、glob、后缀）匹配，支持
include/exclude/exact；存到编辑器状态目录；用户手动保存，不静默写配置。需要先回答：

- 与现有“显式 mode line → 目录 `.eikonal-modes` → 精确文件名 → shebang → 后缀”的优先级；
- 只记 minor/global-minor，还是允许覆盖 major 模式；
- 取消/切回时如何关闭之前自动开的模式。

### 3.5 命令上下文（纪律，不是新机制）

Nyxt 5.1 把 buffer/window/prompt/mode 改成显式参数。eikonal 已有
`define-buffer-command` 注入 buffer 默认值、命令元数据和 agent 调用路径；本任务只做
审计和约定：UI 入口取当前对象，命令体/公共函数尽量显式接收；脚本和 agent 传显式
参数。command 作为泛型函数以支持单条命令 advice 不纳入本任务。

## 4. 切片与顺序

| 切片 | 优先级 | 内容 | 验收 / 证据 |
| :--- | :--- | :--- | :--- |
| NY1.0 协议定界 | P0 | 定 source/suggestion/session API、状态归属、identity/marks/actions 语义、接入哪些视图、与 completion/smex 的边界、异步规则、与 GM2 的兼容边界 | 本页 §3.1 补最终 API/迁移表与状态归属表，并完成 §4.1 清单；不开代码；完成后开 NY1.1 |
| NY1.1 prompt/source 模型 + chooser 适配 | P0 | 模型层 + chooser-pane/card 共用；source/filter/actions/marks；主题/包/debugger 经 `choose-from-list` 走同一模型（调用点是否改 source API 按 §3.1 边界记账）；外观/键位/返回值保持；内部按模型/适配/调用点三步推进 | 模型与 action/marks 探针；GM2 chooser 回归；现有 `choose-from-list` 与多选空 marks 语义；离屏 frame + 真实窗口；`make test` |
| NY1.2 多 source “open anything” | P1 | 一个 prompt 挂 files/buffers/commands/symbols/chats 等 source；可选 composite source；一个入口命令 | source 异步机制（symbols 走后台 fetcher）、筛选、切换 source；空/失败回退；关闭时取消、过期回调丢弃、单 source 失败隔离、frame 线程与上限数字；离屏与真实窗口；composite 未做（可选） |
| NY1.3 命令参数交互提示 | P1 | 把 M-x 的参数读取接到 source 模型（明确 presentation type 与入口）；显式参数不弹；agent/Lisp 调用不阻塞；键绑定缺参保持 CLIM accept；与现有命令元数据/表兼容 | 参数 source/补全/取消/错误探针；现有缺参提示与显式参数行为不退化；agent 路径探针；`make test` |
| NY1.4 typed hooks + once | P1 | 签名记录（含模式宏自动生成的钩子）、只校验显式签名、describe、一次性 handler；保留 depth/local；不匹配在 add/run 时拒绝 | handler 正确/错误签名、自动生成钩子签名、未声明签名放行、once 只跑一次、help 显示、现有钩子回归 |
| NY1.5 模式依赖/级联 | P2 | minor/global-minor 依赖、环检测、手动/自动归属、级联关闭；可选 batch marks；自动 toggler 先评估；`:parent` 与运行时依赖区分 | 依赖顺序、循环拒绝、共用依赖不被误关、关闭清理、模式行/describe 自省、现有模式回归；批量另评估 |
| NY1.6 auto-mode 规则 | P3 / 已 dropped | 记忆手动 mode 开关；路径/项目规则；存储与优先级；做完评估后不进入 NY1 | 评估记录见 §5 |
| NY1.7 smex/completion 协议接入 | P2 / 已 dropped | 先对照 GM2.2/2.5 对 smex 的保留结论与 GM2.6 对补全候选的 dropped；评估后保留现状 | 评估记录见 §5 |

每个切片的验收同时包括：更新受影响文档（[extending.md](../extending.md)、
[command-layer.md](../command-layer.md)、[mode-system.md](../mode-system.md) 等）与公共面
（`eikonal.api` / `eikonal.editor.api` 的 manifest/surface，见
[api-stability.md](../api-stability.md)）；跑 `make test` 与 `make doc-refs`（GUI 切片另有
真窗口/离屏证据）。探针不是门禁。

顺序：NY1.0 → NY1.1 → NY1.2/1.3。NY1.4 与 GUI 主线无直接依赖，可独立开窗；NY1.5 依赖
NY1.1 的 marks（批量部分），依赖/级联部分可独立。NY1.4 与 NY1.5 若并行，先约定
`define-hook` 的签名接口与文件边界（两片都可能碰 `mode-define.lisp`/`mode-hooks.lisp`），
结果分别记账；否则串行。NY1.6/1.7 是评估项，明确可 dropped。

### 4.1 NY1.0 出口清单

1. source/suggestion/session 的 API 签名，含 suggestion 稳定身份、显示属性、marks、
   actions；
2. session 与 chooser-pane/picker 的状态归属表；
3. 现有 `choose-from-list`/`choose-from-list-sync`、smex、completion 的迁移/兼容边界表
   （可写保留现状）；
4. 异步、取消、frame 线程、错误处理规则，明确复用 `eikonal.focus:async-session`；
5. 现有调用点的返回值和多选语义对照（尤其“空 marks”与结果顺序）；
6. 文档/API 面影响清单。

## 5. 结果

### NY1.0 协议定界（2026-12-15）

- 协议落在 `eikonal.editor.base` 的 [prompt.lisp](../../code/gui/clim-esa/prompt.lisp)：
  `prompt-source` / `make-prompt-source`、suggestion plist（`:value` / `:identity` /
  `:source-token` / `:source-index` / `:source-ordinal`）、`prompt-session` /
  `make-prompt-session`、`prompt-session-set-input` / `refresh`、identity marks、actions、
  `prompt-session-submit`。
- 状态归属：session 持有输入 / 过滤结果 / generation / 选中身份 / marks / action / 回调；
  chooser-pane / picker 只持光标、滚动、焦点与绘制。suggestion 保留 chooser item 字段；
  `choose-from-list` 的 item plist 调用点不用改。
- 异步：source 的 `:fetcher` 用 `eikonal.focus:async-session` 的 generation 丢弃过期结果；
  `:dispatch` 把回调投回 frame 线程，`:refresh-callback` 给视图刷新；关闭时 cancel。
- 兼容边界：`choose-from-list` / `choose-from-list-sync` 保留原签名与返回语义；
  `choose-from-prompt` 是新入口。smex/completion 不并入（NY1.7 dropped）。
- 公共面：新协议导出在 `eikonal.editor.base`；没有真实包消费者，暂不加入
  `eikonal.editor.api`；`check-api-surface` 仍绿。

### NY1.1 prompt/source 模型 + chooser 适配（2026-12-15）

- [chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp) 消费 prompt-session：输入/query
  与过滤结果由 session 持有，picker 只显示行；移动/滚动/选中/空格 marks 与 session 同步。
  marks 在 state 里仍保留下标表示，同时映射到 session 的稳定 identity，因此 `choose-from-list`
  的多选空 marks 仍是空表、结果仍按 item 顺序。
- `choose-from-prompt` 支持 source actions：Enter 跑默认 action，Tab 在当前 source 的多个
  action 间循环；`choose-from-list` 内部建单 source session，GM2 主题/包/debugger 调用点不动。
- 改/加文件：`prompt.lisp`（新）、`chooser-pane.lisp`、[picker.lisp](../../code/focus/picker.lisp)
  的 `picker-set-source`、[eikonal.editor.asd](../../code/gui/clim-esa/eikonal.editor.asd)、
  [base/packages.lisp](../../code/gui/clim-esa/base/packages.lisp)。
- 证据：`dev/probes/check-prompt-source.lisp` 26/0（过滤、identity marks、actions、async
  generation/dispatch）；`check-chooser-pane` 17/0；`check-chooser-prompt` 12/0（含多选空
  marks）；`check-chooser-migration` 18/0；`check-ny1-real-window` 5/0（X11 真实窗口）。

### NY1.2 多 source “open anything”（2026-12-15）

- [open-anything.lisp](../../code/gui/clim-esa/open-anything.lisp)：`M-x open-anything` 一个 prompt
  挂 files / buffers / commands / symbols / chats 五个 source。当前目录文件（上限 200）、
  buffers、命令表、符号（上限 500）、chat sessions。
- 每个 source 自带默认 action：文件 `open-path`、缓冲区 `show-buffer`、命令先
  `read-command-arguments` 再走 `execute-frame-command`、符号 `help-show-topic`、chat
  `switch-chat-session` + `show-chat-session`。命令 source 的 action 保留命令元数据路径。
- symbols source 走 `:fetcher` + 后台线程，作为异步 source 的实际使用；失败只让该 source
  为空，不影响其他 source。composite source 未做（设计里明确可选）。
- 证据：`check-open-anything` 10/0（五 source 顺序、默认 action 跟当前 source、Tab 非默认
  action）；`check-ny1-real-window` 5/0；`make test`。

### NY1.3 命令参数交互提示（2026-12-15）

- [extended-command-read.lisp](../../code/gui/clim-esa/extended-command-read.lisp)：M-x 选完命令后，
  若**所有必填参数**都有 `command-argument-completions`（`mode` / `minor-mode` / `member` /
  `or` / `completion`），逐个用 prompt-session + chooser 取参数，选完仍在同一
  `execute-frame-command` 路径执行；多参数逐卡推进，取消不执行。
- 有自由文本 / 节点 / 整数等无候选参数的命令仍整条回退原 `READ-COMMAND-ARGUMENTS`；
  键绑定、Lisp、agent 的显式参数不弹。键绑定的缺参仍走 CLIM accept（未改）。
- 证据：`dev/probes/check-command-argument-prompt.lisp` 11/0（错误 arity 拒绝、无候选
  回落、两参数逐卡、取消不执行、M-x provider 走参数链）。

### NY1.4 typed hooks + once（2026-12-15）

- [hooks.lisp](../../code/mode/hooks.lisp)：`define-hook` 加 `:signature`；`add-hook` 加 `:once`；
  声明签名时校验实参个数与 `(name type)` 类型，未声明签名的钩子放行；handler 的 lambda-list
  拿不到时也不因此拒绝。`:once` 先摘再跑，局部 T 语义与 depth 不变。
- [mode-define.lisp](../../code/mode/mode-define.lisp) 给模式宏生成的 hook/leave/enable/disable
  钩子登记签名；`hook-summary-string` 与 `M-x describe-hook` 输出签名、文档与 handler 列表。
- 证据：`dev/probes/check-hooks-typed.lisp` 8/0；`make test` 通过。

### NY1.5 模式依赖 / 级联（2026-12-15）

- [mode.lisp](../../code/mode/mode.lisp) + [mode-hooks.lisp](../../code/mode/mode-hooks.lisp)：
  minor / global-minor 加 `:depends-on`；依赖必须同作用域，自依赖 / 跨作用域 / 环在定义或
  注册时拒绝。开启先开依赖并记原因（`:manual` 或依赖它的模式对象）；共用依赖不因关掉一个
  依赖者而误关；关闭一个模式先关依赖它的活跃模式，自动带起且没有开启原因的依赖一起关闭。
  `:parent` 仍是定义继承，不是运行时依赖。`describe-mode` 帮助页显示依赖。
- 证据：`dev/probes/check-mode-dependencies.lisp` 12/0；`make test` 通过。

### NY1.6 auto-mode 评估（dropped）

- 评估：规则按项目 / 路径 / glob 匹配、记住手动开关的方向可做，但需要先定规则与
  `.eikonal-modes` / 显式 mode line / codec 的优先级、只记 minor 还是覆盖 major、自动带起
  模式的关闭/取消语义。NY1.5 的开启原因表可以复用，但这些优先级问题未收敛，且不是 prompt/
  source 主线。
- 结论：NY1 不做 auto-mode，保留现有文件类型/目录覆盖/手动 toggle；有真实需求时另立任务。

### NY1.7 smex / completion 接入评估（dropped）

- GM2.2/2.5 已记录 smex 保留独立浮层（高频局部重画、候选模型独立）；GM2.6 已把 minibuffer
  `complete-input` 判定为补全语义并 dropped。NY1.3 只在参数读取上用了 prompt-session，
  没有替换 smex 的命令选择或 completion-at-point。
- 结论：没有新的性能/交互证据前不重开；保留现状。

### 遗留 / 未做

- prompt/source API 仍只在 `eikonal.editor.base`，未进 `eikonal.editor.api`；有真实包消费者
  再收共享面。
- NY1.3 的 source 参数选择只接 M-x 的“全部参数有补全候选”命令；键绑定缺参仍是 CLIM accept，
  混合“有候选 + 无候选”参数的 M-x 命令整条回退原读法。
- NY1.2 没有 composite source（可选）；多 action 用 Tab 循环而非弹出的 action 列表。
- 真实窗口证据是 X11 探针（`check-ny1-real-window`），未做长时间人工效果确认；状态仍为
  completed（待效果确认）。
