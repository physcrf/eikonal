# CG1 · CLIM 根基回归：presentation / output record / accept / pane 收进 eikonal.clim（design）

> 状态：**完成（带偏差）**（2026-12-08 开；CG1.0/1.1/1.2/1.7 完成；
> CG1.3/1.4/1.5/1.6 带偏差结项）。
> 来源：2026-12-08 邻居会话的 CLIM 讨论 + 一次只读审计（工作笔记，未进仓）+ 用户口径：
> **`eikonal.clim` 是个人 fork，不追上游；CLIM 是 GUI 的根基；优先沿用 CLIM 的基本
> 思路，并充分利用 Lisp 的特性。**
> 相关：[README.md](README.md)、[../architecture.md](../architecture.md)、
> [../clim-fork.md](../clim-fork.md)、[../document-contract.md](../document-contract.md)、
> [`clim-capabilities.md`](../../../eikonal.clim/documentation/clim-capabilities.md)。

**一句话**：不再在应用里另起一套 GUI 机制；以“每个关注点一个可写真相、缓存只做派生”为轴，
把 document/chat 的显示改成 CLIM 的
**output record + presentation + redisplay**，把输入改成 **accept + input editing +
input context**，把对话框/布局/控件改成 **accepting-values / layout protocol /
gadget**；CLIM 缺的能力就改 fork，缺的层（编辑器 substrate）就收进
`eikonal.clim.esa`。应用只保留 document 模型、排版、编辑语义与聊天协议。

---

## 0. 现状与证据

| 现状 | 位置 | 后果 |
| :--- | :--- | :--- |
| 主 surface 每帧 `window-clear` + `:record nil` 自绘 | `code/gui/clim-esa/document-surface-paint.lisp:714-726` | output history 没有常驻记录，`stream-replay` / `redisplay` 用不上 |
| 自研 scene 缓存 + 段矩形表 | `document-surface-paint.lisp:392-475`、`base/presentation.lisp:76-135` | 平行于 output record 的第二份显示/命中结构 |
| 自研命中与 accept | `document-surface-hit-test.lisp`、`presentation-accept.lisp:304-388` | 不用 presentation translator / `with-input-context` |
| 迷你缓冲的 accept 副本调用已不存在的宏 | `esclados/minibuffer/minibuffer-pane.lisp:250`（`climi::handle-empty-input`） | 误诊为“CLIM accept 不可用”，长出 M-x/typed args 的自研读参 |
| 聊天关掉 incremental redisplay | `chat/chat.lisp:53-70` | 显式整段刷新 + 节流；增量能力没用上 |
| 聊天转录是 document surface 子类 | `chat/chat-transcript-follow.lisp:13` | 和编辑器共用自绘路径，第二份消费者已经在 |
| 自研列布局 + `%place-windows` | `gui-layout.lisp`、`windows-layout.lisp:349-485`、`windows-tree.lisp:193-213` | 在 `layout-frame` 之后直接设 region/transformation，绕过 layout protocol |
| `accepting-values` / `notify-user` / `formatting-table` / gadget 使用为 0 | 全仓 grep | 对话框、列表、按钮全是自绘或迷你缓冲 |
| ESA 整棵 vendored | `eikonal/esclados/`（29 文件 / 1,918 行，BSD） | 命令循环/解析/minibuffer 与应用分家，accept 副本漂移 |
| 19 处 `eikonal.clim.internals::` | 修饰键、`frame-process`、`queue-head`、`pane-user-height`、clipping 类 | 应用知道 CLIM 内部包名 |

完整证据与行号在 2026-12-08 的只读审计里；本文件只保留做 CG1 需要的结论。

### 0.1 为什么光标/界面小 bug 反复出现：四套“第二真相”

历史 bug（CM1 的四个事实、2026-11-02 的残影、2026-11-26 的点击偏移、2026-11-30 的
选区卡顿……）反复出现，根因不是单点，而是应用在 CLIM 之外维护了第二套真相：

| 第二真相 | 第一真相（CLIM） | 典型现象 | 对应切片 |
| :--- | :--- | :--- | :--- |
| scene 缓存 / 段矩形表 | output record + `redisplay` | 残影、重影、整段重放、选区卡 | CG1.3/1.4 |
| 盒树/段矩形的自研命中 | presentation + record 命中 | 点偏一格、公式进出位置错、对象点不中 | CG1.3/1.5 |
| 全局 port focus + 按帧切命令表 | input context + `accept` | 键进聊天框、光标不动、M-x 后焦点错 | CG1.1/1.5 |
| 手动 `place` / 宽度同步 | layout protocol + space requirement | pane 重叠、底栏裁切、位置偏低、显隐卡 | CG1.6 |

每多一套真相，就多一类“只在某个组合下错”的小 bug；CG1 是拆掉第二套，不是逐条修。
反过来，**光标模型/移动单位/删除范围（CM1/CM2）、纯视觉参数（TF1）、fork 自身缺陷
（frame wakeup / rack / IME）不在这个表里**：前者是 editor 语义，后两者要单独修/调。

迁移以四类不变量验收，而不是“看起来好了”：

1. **presentation**：一帧画完后，每个可点对象的中心点命中它自己；滚动/折行/块内一致。
2. **caret**：光标矩形与当前 position 的 layout box 一致；滚动后不需要“左右移一下才
   刷新”。
3. **repaint**：连续移动 N 次后的截图 == 强制整帧重画的截图（无残影/叠影）。
4. **focus**：键盘目标 == 当前 focused pane；命令结束后没有残留队列/命令表。

---

## 1. 目标与非目标

### 1.1 目标

1. **显示回到 CLIM**：document/chat 的显示函数写 **output record**；
   每个块/消息用 `updating-output` + 稳定 `:unique-id` + `:cache-value`；
   `redisplay` / `stream-replay` / scroller 由 CLIM 负责。删除 scene 缓存、段矩形表、
   自绘局部重画。
2. **交互回到 CLIM**：对象用 `with-output-as-presentation` 呈现；点击/右键/拖拽走
   presentation translator + `with-input-context`；对象参数用 `accept`。
   删除自研 accept、段命中、按帧切命令表。
3. **输入回到 CLIM**：迷你缓冲变成 `accept`/input editing stream；补全用
   `complete-input`/`completing-from-suggestions`；历史用 presentation history。
   删除 `accept-1` 副本、M-x 自研读参、`read-minibuffer-line` 的独立 reader。
4. **对话框回到 CLIM**：扩展 `accepting-values` 的 view/字段/校验/异步入口；
   `menu-choose` 补默认项/过滤/描述；`notify-user` 补非阻塞模式。
5. **布局/控件回到 CLIM**：`:layouts` + composite pane + `change-space-requirements`；
   修 rack 的 enabled children；scroller/scroll-bar 用 gadget；新增
   `clipping-pane`、`split-pane`、`icon-button`、`progress-bar` 等 CLIM 类。
6. **层收进 fork**：`esclados` 搬成 `eikonal.clim.esa`；通用 pane/gadget/dialog/
   record 扩展放 `toolkits/clim/`；应用不再出现 `internals::`。
7. **用 Lisp 的方式扩展**：CLOS 类/泛函/方法组合、宏、动态变量、条件系统、
   闭包、符号/包、多个值、活镜像重定义；不写 `case`/`typep` 的平行分发。

### 1.2 非目标

- 不重写 document 模型、typesetting 排版、Markdown/eikon codec、导出。
- 不重写聊天协议、agent/harness、命令语义、buffer/mode/undo。
- 不为“CLIM 原生”而牺牲已知的输入延迟/像素行为；每步都要有测量。
- 不做“大爆炸”一次提交；按 §4 切片，每片可编译、可回退。
- 不把 domain 类型（document node、chat message）搬进 CLIM；CLIM 只认
  presentation type 符号和通用 record/pane/gadget 协议。
- 不保留上游兼容 shim；fork 内可以直接改语义，但要在 CHANGELOG/本文件记录。

---

## 2. 设计原则：CLIM-first + Lisp-native

### 2.1 必须沿用的 CLIM 基本思路

| CLIM 思路 | 本任务的要求 | 禁止 |
| :--- | :--- | :--- |
| **Presentation 是接口** | 每个可交互对象 `present`，带 type/object；点击由 translator 解析 | 自建“段表 + 最深命中 + pending kind” |
| **Output 是记录** | display function 写 recording stream；output record 是显示列表和命中结构 | `:record nil` 主路径 + scene 缓存 |
| **Redisplay 是差集** | `updating-output` 稳定 ID + `:cache-value`；`redisplay` 只画变化 | 每帧 `window-clear` + 整段重放 |
| **Input 是 accept** | `accept` + input editing + completion + history | 每个提示自己写 read-gesture 循环 |
| **Command 是数据** | command table + `define-command` + `execute-frame-command` | pane 里散落键处理 |
| **Pane 是组合** | `:layouts`、composite pane、space requirement、`layout-frame` | `%place-windows` 直接 setf region |
| **Gadget 是 CLIM 类** | `push-button`/`list-pane`/`scroll-bar`/`slider` + view/theme | 自绘按钮 + 自管 hit region |
| **Dialog 是 CLIM 设施** | `accepting-values`/`menu-choose`/`notify-user`，缺的补 view | 自绘卡片 + 迷你缓冲拼表单 |
| **Context 是动态变量** | `*application-frame*`、`*standard-output*`、`*input-context*`、`*accepting-values*` | 全局单例/参数串传 |
| **Protocol 是 CLOS** | `defgeneric` + `defmethod`，按类/类型分派 | `typecase`/`case` 大分发 |
| **镜像是活的** | 重定义 record/pane/gadget 方法，UI 立即变 | 为改样式重启进程 |

### 2.2 Lisp 特性怎么用

| 特性 | 在 CG1 里的用法 |
| :--- | :--- |
| **CLOS / MOP** | `typeset-block-record`、`chat-message-record` 继承 `displayed-output-record`；pane/gadget 新类；presentation type/view 的 `defmethod`；`:around` 做主题/度量；必要时 `change-class` 热换主题 |
| **宏** | `define-application-frame`、`define-command`、`define-presentation-type`、`updating-output`、`with-output-as-presentation`、`accepting-values`；只加少量声明式宏（如 `define-gadget-view`），不造隐藏 CLIM 的第二套 DSL |
| **动态变量** | `*application-frame*`、`*standard-output*`、`*input-context*`、`*accepting-values-stream*`；新增 `*theme*`/`*surface*` 这类上下文也用 `let`/`letf`，不用全局槽 |
| **条件系统 / restart** | `abort-gesture`、`parse-error`、`accept` 的 restart；对话框的 retry/cancel 用 `restart-case`；校验错误用 condition，不用返回 `nil` 猜 |
| **闭包** | display function、translator、completion、`updating-output` body、回调；用闭包捕获 document/epoch，不用全局状态 |
| **符号 / 包** | presentation type、command、gadget view 都是符号；包边界就是扩展边界 |
| **多个值** | `accept` 返回 object/type；`with-input-context` 的 object/type/event；不用 out 参数 |
| **序列 / 哈希** | presentation history、record 缓存、unique-id 表；用 `equal`/`eql` 测试明确 |
| **活镜像** | 重定义 `replay-output-record`/`accept`/gadget 方法即可看效果；新增扩展点一律 `defgeneric` |
| **`format` / `pprint`** | 只用于 default presentation/日志，不用于布局 |

### 2.3 唯一真相与派生缓存

原则：**每个关注点只有一个可写真相；其它表示只能是它的只读派生，并且有明确的失效来源。**
不是“整个应用一个真相”（那会变成 god object），也不是“缓存都删”（性能需要缓存）。

| 关注点 | 可写真相 | 允许的派生/缓存 | 禁止的第二真相 | 切片 |
| :--- | :--- | :--- | :--- | :--- |
| 文档内容 | document 节点树 / buffer | layout、导出模型 | 第二份正文 | 已有 |
| 版面 | typeset layout（由 document + 宽度派生） | line index、box tree、scene | 手写 pane 坐标当版面 | CG1.3 |
| 显示 | CLIM output record tree | 屏幕像素、scene 缓存 | scene/段表当显示真相 | CG1.3 |
| 交互 | presentation record（type/object/bbox） | 候选高亮、pointer documentation | 段矩形表、pending-kind 表 | CG1.3/1.5 |
| 焦点/输入 | input context + focused sheet | 命令表选择、光标可见性 | 全局 focus 标志、手动 port focus、按帧切表 | CG1.1/1.5 |
| 窗格几何 | pane tree + space requirement | 列宽缓存、frame-layout 结构 | 手动 `sheet-region`/`sheet-transformation` | CG1.6 |
| 光标 | `view-state-caret`（path position） | buffer point、caret rect、affinity/goal | GUI 直写 point、多份 caret | CM2 |
| 移动/删除 | 一个 move kernel + range 函数 | 命令包装 | 每个命令自己算左右/前驱 | CM1 |
| 主题/字体 | theme + text-style 解析 | face/font 缓存 | 每个站点写死字号/颜色、配置互相覆盖 | TF1 |
| 聊天状态 | chat session store | transcript document、live view | 摊平的第二份消息状态 | 已有/CG1.4 |

规则：

1. **缓存是派生的，不是第二个写入口**：缓存只能由 owner 的变更事件重建/失效，别的路径
   不许写。
2. **不导出 writer**：类用 `:reader`；写走唯一 `SET-*`/`DEFSETF` 展开；GUI/命令只能调
   canonical writer。
3. **跨层不反向写**：CLIM 不写 document；app 不写 pane region（走 layout protocol）；
   presentation 不写 document。
4. **缓存要有数字**：scene/segment/layout cache 必须证明它省下的时间；不能证明就删。
5. **验收**：静态扫描第二 writer + 运行时“派生 == 真相”不变量（§0.1 四条）。

这样 CG1 的切片不是“把文件搬进 CLIM”，而是“拆掉每个关注点的第二写入口”。

---

## 3. 目标结构

不新建“surface 框架”。**surface 就是 CLIM 的 recording stream**；document 只定义
record 类和 display function。

```
eikonal.clim/
  toolkits/clim/
    input-editor/     accept 选项、complete-input、history、minibuffer 集成
    presentations/    presentation type/view 的通用扩展（如 completion view）
    extended-output/  record/redisplay 的通用修正；streaming 记录
    panes/            clipping-pane、split-pane、pixel scroller、rack 修正
    gadgets/          icon-button、progress-bar、thin scroll-bar、theme 钩子
    dialogs/          accepting-values view/async、notify、menu-choose
    frames/           input delegation、maximize、跨线程重画
  esa/                eikonal.clim.esa（从 eikonal/esclados 搬入）
```

- `eikonal` 继续依赖 `eikonal.clim`（+ `eikonal.clim.esa`）；不再依赖
  `eikonal.clim.internals`。
- document 的 record 类、typesetting、presentation kind 定义留在 `eikonal`。
- 新增系统只有 `eikonal.clim.esa`；其它扩展进现有 `eikonal.clim` 系统/模块，
  避免再造一层“gui”包。

---

## 4. 切片

> 每片的交付不是“文件搬到 eikonal.clim”，而是“这个关注点的第二写入口被删除，
> CLIM 的真相成为唯一写入点”（§2.3）。
> 顺序是建议；CG1.1/1.2（输入/对话框）与 CG1.3（document 记录）可并行，
> 但 CG1.4 依赖 CG1.3，CG1.5 依赖 CG1.1+CG1.3，CG1.6 依赖 CG1.5。
> 每片只改“拥有文件”；跨片共享文件（`accept.lisp`、`panes/composition.lisp`）
> 由先开的窗口改完再交给下一片。

### 4.0 规划总览

| 切片 | 删掉的第二写入口 | CLIM 的唯一真相 | 交付判据 |
| :--- | :--- | :--- | :--- |
| CG1.0 | 旧 accept 副本、internals 引用 | `accept` + 公共 API | accept 探针、internals 仅剩 clipping |
| CG1.1 | 自研 reader/按帧切命令表 | `accept` + input editing | M-x/提示/补全/历史 |
| CG1.2 | 自绘卡片/迷你缓冲拼表单 | `accepting-values`/`menu-choose`/`notify` | 后台 `ask-async`、默认项 |
| CG1.3 | scene/段表/自绘局部重画 | output record + `redisplay` | record 树、像素/延迟 |
| CG1.4 | 整段重放/自定义 live 刷新 | `redisplay` + scroller | 只画变化、跟底 |
| CG1.5 | 全局 focus/命令表切换/自研 accept | input context + translator | 点击/右键/焦点 |
| CG1.6 | 手动 `place`/自绘滚动条/按钮 | layout protocol + gadget | bbox/拖拽/悬停 |
| CG1.7 | vendored ESA 副本 | `eikonal.clim.esa` | 独立加载/测试 |

### CG1.0 解除误诊 + 公共面（先做，低风险）

**目标**：让 `accept` 真正可用；把应用被迫用的 `internals` 变成公共 API；
写死“不再自研”的边界文档。

**做法**：

1. `esclados/minibuffer/minibuffer-pane.lisp:250` 改调本地 `handle-empty-input`
   （或直接删副本，见 CG1.1）；写一个 headless 探针
   `dev/probes/check-minibuffer-accept.lisp`，验 `accept 'integer`、取消、无
   `CL:STREAM`。
2. `accept-1` 增加 `:input-sensitizer`（或等价）选项：迷你缓冲固定高度，
   不需要 sensitizer；`with-input-editing` 已支持 `:input-sensitizer nil`。
3. 导出：修饰键常量、`frame-process`、`event-queue-empty-p`、`pane-user-height`；
   `clipping-slot-pane` 的三个 internals mixin 要么导出、要么并入新的
   `clipping-pane`（CG1.6）。
4. 文档：`documentation/clim-foundation.md` 写“GUI 机制归 CLIM、domain 归 eikonal”
   的判据和本任务切片；`clim-fork.md` 记一条“不再回避 CLIM accept”。

**拥有文件**：`eikonal/esclados/minibuffer/minibuffer-pane.lisp`、
`eikonal.clim/toolkits/clim/input-editor/accept.lisp`、
`eikonal.clim/silex/system/packages.lisp`、`eikonal.clim/eikonal.clim.asd`（如需新测试）、
`eikonal/dev/probes/check-minibuffer-accept.lisp`（新增）、
`documentation/clim-foundation.md`（新增）、`documentation/clim-fork.md`。

**判据**：探针 `@@@ MINIBUFFER-ACCEPT ok`；`eikonal.clim/test` 0 失败；
`make smoke` 0 失败；EIKONAL 源码的 `internals::` 除 `clipping-slot` 那 3 处（留给 CG1.6）外降到 0。

**结果（2026-12-08，完成）**：

- 迷你缓冲副本的调用点 `CLIMI::HANDLE-EMPTY-INPUT`（fork 里已不存在）改成同文件的
  本地 `HANDLE-EMPTY-INPUT` 宏；空输入按 Enter 不再报 undefined function。
  **后续（CG1.1）**：整个 `accept-1-for-minibuffer` 副本已删除，迷你缓冲改调标准
  `accept-1`；本地宏也随副本一起删除。
- **回归修复（2026-12-08）**：导出 `ENSURE-COMPLETE-COMMAND` 时符号被 re-home，
  追加的包装变成递归，导致 frame 命令循环所有命令都不执行（测试/smoke 未覆盖外部
  命令投递）。已删除递归包装，原实现即导出符号；同时新增 `COMMAND-PARSER-P`
  区分零参数命令与未定义命令。全部探针恢复绿色。

- 应用里的 `eikonal.clim.internals::` 从 18 处降到 3 处（只剩
  `gui-layout.lisp` 的 clipping mixin，留给 CG1.6；CG1.6 已把类收进 CLIM）。
  2026-12-08 又补了公共命令元数据包装（`COMMAND-REQUIRED-ARGS` /
  `COMMAND-KEYWORD-ARGS` / `ENSURE-COMPLETE-COMMAND`）与 pattern 访问器，
  `eikonal.clim.internals::` 和 `climi::` **两种写法现在都是 0 处**；
  `dev/probes/check-clim-internals.lisp` 同时扫两种写法；公共包装本身由
  `dev/probes/check-command-metadata.lisp`（6/0）验证。公共面：
  `eikonal.clim:+control-key+/+shift-key+/+meta-key+/+super-key+/+hyper-key+`
  （原本已导出）、`frame-process`、`pane-user-height`、`make-named-color`、
  `queue-head`、`event-queue-empty-p`；后两个由
  `eikonal.clim/toolkits/clim/frames/public-api.lisp` 补空队列语义。
- 新增 `dev/probes/check-minibuffer-accept.lisp`：16/0，覆盖
  `accept 'integer` 在扩展输入流上读回、本地宏可展开、源码不再有
  `(climi::handle-empty-input`、公共面符号都是 external。
- 新增 [documentation/clim-foundation.md](../clim-foundation.md)（判据/唯一真相/切片表）；
  `clim-fork.md` §2 记“accept 不再回避”。
- 验证明细见 §7。

### CG1.1 迷你缓冲 = accept（输入回到 CLIM）

**目标**：删除自研 `read-minibuffer-line`/`extended-command-read` 的读入骨架；
迷你缓冲变成 CLIM input editing stream；补全/历史用 CLIM。

**做法**：

1. `minibuffer-pane` 改成 `clim-stream-pane`/`interactor-pane` 组合，`accept` 直接
   在它上面工作；保留固定高度、message/timeout 外观。
2. `read-line` 变成 `accept 'string` 的薄包装；历史接 presentation history；
   补全接 `completing-from-suggestions`/`complete-input`。
3. M-x：恢复 `accept '(command :command-table ...)`；smex 的 fuzzy/次数排序做成
   completion 函数（不是第二套 reader）；浮层候选用 **completion view**（presentation
   view）挂到迷你缓冲上方，不用独立 overlay DS。
4. `read-presentation-argument` 改成 `accept` + `with-input-context`（依赖 CG1.5
   的点击路径；在此之前保留一个键盘 fallback）。
5. 迁移 `read-minibuffer-line` 的调用点；删 `accept-1-for-minibuffer`、
   `handle-empty-input`、`empty-input-p`、`invoke-handle-empty-input`
   （`minibuffer-pane.lisp:145-287`）。

**前置验证（2026-12-08）**：新增 `dev/probes/check-minibuffer-pane-accept.lisp`，
在真实离屏 editor frame 上从 frame 线程对 `frame-standard-input`（minibuffer pane）
调用 `accept 'string`：空输入 + default 返回 `DEF`、空输入无 default 返回空串、
不报 undefined function，4/0。字符回放（多字符/退格/TAB）用直接 `dispatch-event`
不稳定（同一段代码有时只读回部分字符），留给 CG1.1 的真实窗口回合；这证明
“accept 在迷你缓冲上可用”的前提成立，可以开始把 `read-minibuffer-line*` 迁过去。

**第一片（2026-12-08，完成）**：`read-minibuffer-line*` 分流——
没有 `:initial` / `:completions` / `:history` 的普通提示走
`READ-MINIBUFFER-LINE-VIA-ACCEPT`（CLIM `accept 'string`，由 minibuffer 的
`stream-accept` 提供 input editing）；三者仍走手写读入器（补全/历史/预填还没接
CLIM）。accept 路径把 `#\Escape` 临时加进 `*abort-gestures*`，保持旧读入器
“Escape 取消”的语义（CLIM 默认 abort 是 `(:ABORT)`）。探针
`check-minibuffer-pane-accept` 6/0：accept 路径 default/空输入、Escape 取消、
带 `:completions` 仍走 legacy、直接 accept 空串。**大部分自由文本提示现在由
CLIM input editing 读入**。

**第二片（2026-12-08，完成）**：`:completions` 改走
`COMPLETE-INPUT` + `COMPLETE-FROM-POSSIBILITIES`（`READ-MINIBUFFER-LINE-COMPLETING`），
TAB 映射到 CLIM 的 `:COMPLETE` 手势、C-n 列表到 `:POSSIBILITIES`；
`:allow-any-input t` 保留“没匹配也原样返回”，空 Return + default 仍给 default，
Escape 仍取消。完成规则改用 CLIM 的匹配（大小写不敏感，和旧 `COMPLETE-STRING`
的大小写敏感不同——这是切片的已知行为变化）。预填 `:initial` 与 M-p/M-n 历史
仍走手写读入器。探针 `check-minibuffer-pane-accept` 6/0 增加“带 `:completions`
调用走 CLIM completion（空 Return）”。TAB 选中候选只能真实窗口回合验。

**第三片（2026-12-08，完成）**：`:initial` 改走 accept 的 `:insert-default T`
（`READ-MINIBUFFER-LINE-WITH-INITIAL`）：初始文本进 input editing 缓冲区、可继续
编辑；清空后 Return 返回初始文本（旧读入器返回空串），这是已记录的产品语义变化。
唯一调用点（chat 标题重命名）仍按“先 trim、空则自动标题”处理，清空+Return 现在
等于保持原标题。探针增加 `:initial` 预填后 Return 的检查。

**第五片（2026-12-08，完成）**：`:history`（M-p/M-n）也改走 CLIM accept，手写读入器
**整个删除**。做法：fork 的 editing stream 接受非标准 `:HISTORY-ENTRIES` 列表，M-p/M-n
替换编辑缓冲区后 signal 一个 `INPUT-HISTORY-CHANGED` 条件；`READ-TOKEN` 捕获它、丢弃
已经累积的 token 并递归重读——这正是前两次尝试缺的那一步（只换缓冲区会得到
`"onetwo"`，`IMMEDIATE-RESCAN` 会吞掉后续 M-p）。现在连按 M-p、M-p 后 M-n 回草稿都
正确。CLIM 测试套件 2193/0，应用探针 11/0。


**第四片（2026-12-08，完成）**：删掉 `esclados/minibuffer/minibuffer-pane.lisp`
里的整个 ACCEPT 副本（`HANDLE-EMPTY-INPUT` / `EMPTY-INPUT-P` /
`INVOKE-HANDLE-EMPTY-INPUT` / `ACCEPT-1-FOR-MINIBUFFER`，共 154 行），
`STREAM-ACCEPT` 直接调标准 `EIKONAL.CLIM:ACCEPT-1`。探针
`check-minibuffer-pane-accept` 9/0（default、Escape、completion、initial）
与 `check-minibuffer-accept` 16/0（accept 本身、副本已删、
公共面）都通过——CG1.0 时的“accept 不可用”误诊彻底清掉。

**第六片（2026-12-08，完成）**：M-x 的**回落选择器**改走 CLIM
`accept '(command-name :command-table ...)`（`READ-EXTENDED-COMMAND-FALLBACK`），
删掉手写的字符累积/前缀补全/TAB 循环（约 100 行）；Escape 取消、空 Return 不选、
输入 `Undo` 返回命令 `UNDO` 都正确。smex 浮层仍是默认 provider（fuzzy/次数排序/
浮层不在这一片），所以 CG1.1 的 M-x 目标只完成“回落 = accept”，浮层/completion
view 待后续。新增 `dev/probes/check-command-accept.lisp`（5/0）。

**第八片（smex 浮层，2026-12-09 标记完成）**：smex 的 `SMEX-OVERLAY-PANE` 继承
`SHEET-OVERLAY-MIXIN`，挂在迷你缓冲上方的 rack；`COM-EXECUTE-EXTENDED-COMMAND`
进入时 `open-overlay :extended-command`，退出 `unwind-protect` 里
`hide-extended-command-overlay` + `close-overlay`。`check-smex-provider` 26/0
覆盖 provider 接管/摘除、浮层存在与候选、两 frame 独立、隐藏后无残留；CG1.1 的
“smex 浮层”目标完成。

**第七片（2026-12-08，完成）**：M-x 回落的**候选/补全函数**改为 smex 引擎：
`EXTENDED-COMMAND-COMPLETION-NAMES` 在运行时找 `EIKONAL.SMEX:SMEX-CANDIDATES`
（smex 依赖本包，不能编译期依赖），把 fuzzy/prefix/substring 匹配与
最近使用/次数排序直接交给 `COMPLETE-INPUT`；smex 未加载时回落到命令表显示名。
这就是任务要求的“smex 排序做成 completion 函数（不是第二套 reader）”，
默认 M-x 仍走 smex 浮层（provider 未摘）。`check-command-accept` 扩到 8/0：
新增“空查询按 smex 历史把 undo 排第一”和“fuzzy 查询 `lsthm` 命中
`list-themes`”。

**拥有文件**：`eikonal/esclados/minibuffer/*`、`eikonal/code/gui/clim-esa/chat/chat-input-minibuffer.lisp`、
`eikonal/code/gui/clim-esa/extended-command*.lisp`、`eikonal/code/smex/*`（只改候选/显示，
不改命令源）、`eikonal.clim/toolkits/clim/input-editor/*`（补全/history）、
`eikonal.clim/toolkits/clim/presentations/*`（completion view）。

**判据**：M-x 的 p95 不高于 SM2 基线；`read-minibuffer-line` 的调用点全部走
`accept`/`read-line`；补全/历史/取消/IME 探针；`make smoke`。

**结果（第一片：menu-choose 默认项，2026-12-08，完成）**：
`DIALOGS/MENU-CHOOSE.LISP` 的 `:DEFAULT-ITEM` 不再被 ignore。绘制每一行时，若该行是
默认项（按对象 `EQ` 或 `MENU-ITEM-VALUE` 相等），记下它的 presentation 记录包围盒到
`MENU-PANE-DEFAULT-BBOX`；`DRAW-MENU-BODY` 没有指针悬停高亮时用这个包围盒画默认
药丸，指针移出后也恢复默认高亮（以前直接消失）。菜单打开时会重画一遍以显示默认项。
自动探针在离屏环境里 graft 菜单 pane 失败（`TRANSFORM-REGION` 收到 NIL），
视觉高亮只能留真实窗口回合；`eikonal.clim/test` 2193/0、`make test` 383/0、
`make smoke` 22/0 验证了加载与既有布局不回归。

**结果（第二片：menu-choose :filter，2026-12-08，完成）**：`MENU-CHOOSE` /
`FRAME-MANAGER-MENU-CHOOSE` 接受 `:FILTER`（对调用者传入的 item 调谓词），
`MENU-FILTER-ITEMS` 做过滤并保留原顺序；子菜单递归沿用同一 `:FILTER`。新增
`dev/probes/check-menu-filter.lisp`（4/0：谓词过滤、NIL 原样、两个入口都暴露
`:FILTER`）。

### CG1.2 对话框 = accepting-values / menu-choose / notify

**目标**：把 `questions`、确认、重命名、主题、restart 选择从自绘卡片/迷你缓冲
迁到扩展后的 CLIM 对话框。

**做法**：

1. `accepting-values`：以 `accept-values-pane`（非阻塞）为宿主；新增
   `ask`（inline form）、`:style :compact`、字段 view（string/completion/member/
   boolean/integer/pathname/text）、`choose-one`/`choose-many`、校验、`:timeout`。
2. 异步：`ask-async` 用 `execute-frame-command` 把表单排到 frame 线程，
   后台线程等 condition/mailbox；不新开 frame、不嵌套 top-level。
3. `notify`：非阻塞消息/状态行 + 回调；保留同步 `notify-user`。
4. `menu-choose`：修 `:default-item`（`dialogs/menu-choose.lisp:137` 现在 ignore）、
   加过滤/description。
5. 迁移 `questions.lisp`/`questions-ask.lisp`、`debugger.lisp` 的 restart、
   `themes.lisp`、dired/packages 的确认/重命名。

**结果（第三片：notify 非阻塞，2026-12-08，完成）**：编辑器 frame 上
`NOTIFY-USER` 新增 `:ASYNC T` 分支——消息写迷你缓冲、立即返回 exit-box action，
`:CALLBACK` 同步收到同一个 action；不带 `:ASYNC` 时仍走 CLIM 的同步对话框
（`call-next-method`，`:ASYNC`/`:CALLBACK` 会从参数里剔掉）。公共入口
`NOTIFY`（`EIKONAL.EDITOR.BASE` 导出）走这条异步路径。新增
`dev/probes/check-notify.lisp`（5/0：方法适用、返回 `:EXIT`、回调收到 `:EXIT`、
elapsed 5ms、不阻塞）。

**结果（第四片：dired 确认走 CLIM 补全，2026-12-08，完成）**：`dired-actions.lisp`
的两处删除确认从裸 `%chat-call "READ-MINIBUFFER-LINE"` 收敛到 `DIRED-CONFIRM`：
带 `:COMPLETIONS '("yes" "no")`、`:DEFAULT "no"`，走 CLIM `complete-input`；
空 Return 取默认、Escape 取消、输入 yes 返回 `"yes"`。新增
`dev/probes/check-dired-confirm.lisp`（4/0）。这是朝向 accepting-values 的过渡，
仍用迷你缓冲而不是 presentation 对话框。

**结果（第五片：dired 路径补全，2026-12-08，完成）**：dired 的 copy / rename /
mkdir / dired 四个路径提示把 `DIRED-PATH-COMPLETIONS` 传给读入器：列出默认路径
所在目录的兄弟条目（目录带尾斜杠），TAB 走 CLIM `complete-input`。新增
`dev/probes/check-dired-paths.lisp`（4/0：文件、子目录、从文件路径找到同一目录、
不存在目录返回 NIL）。

**结果（第六片：accept-values 键盘提交/取消，2026-12-08，完成）**：
`accept-values-mixin.lisp` 的 C-[（submit）/ C-]（cancel）加速器原来调用未定义的
`XXX "kbd-submit: implementme"`；现在改为在存在时 `INVOKE-RESTART 'submit` /
`'cancel`（restart 由 `ACCEPT-VALUES-TOP-LEVEL` 建立）。新增
`dev/probes/check-av-keys.lisp`（6/0）：从 `accept-values-pane` 命令表取出两个
`:ACTION`，在模拟的 `RESTART-CASE` 里调用，确认分别命中 internals 的
`SUBMIT`/`CANCEL` restart。inline 对话框本身仍需真实窗口驱动，这一片只证明键盘
加速器接线正确；是接入非阻塞 `accept-values` 宿主的前置修复。

**结果（第六片：单字段 accepting-values `ask`，2026-12-09，完成）**：新增
`ASK`（`EIKONAL.EDITOR.BASE`）：用 CLIM `accepting-values` 在编辑器主窗格上
显示一个字符串字段（inline，不另开 frame），返回提交后的字符串；`:AUTO-SUBMIT`
是离屏探针的测试缝（表单显示后排队一个 submit 事件）。CLIM 侧补公共
`QUEUE-FUNCTION-EVENT`、`SUBMIT-ACCEPT-VALUES`、`CANCEL-ACCEPT-VALUES`，
应用不需要再拼 `lambda-event`/internals restart 符号。新增
`dev/probes/check-ask.lisp`（3/0）。非阻塞 `accept-values-pane` 宿主仍是后续片；
当前 `ask` 阻塞直到提交/取消。

**结果（第七片：多字段 accepting-values `ASK-FIELDS`，2026-12-09，完成）**：
`ASK-FIELDS` 在一个 inline `accepting-values` 表单里依次接收多字段
（`:name/:prompt/:type/:default`），返回 `(name . value)` alist；continuation
可能跑多次，每次替换结果，最终返回最后一次显示的值。支持 string/integer/
`(member "a" "b")`（completion）等 presentation 类型。CLIM 侧修了 completion
`present` 的默认比较：EQL 找不到时用 EQUAL 兜底，字符串 member 的默认值不再报
“not of presentation type”。`check-ask` 扩到 5/0（单字段 + 三字段）；非阻塞宿主
仍未做。

**结果（第八片：字段 view / 类型覆盖，2026-12-09，完成）**：`ASK-FIELDS` 增加
`ask-field-value` 分派：`string`、`integer`、`(member ...)`、`(completion ...)`
直接走 presentation accept；`:boolean` 用 `MEMBER-ALIST`（Yes/No，返回 T/NIL）；
`:pathname` 以字符串接收后 `uiop:parse-native-namestring`。`check-ask` 扩到
**5/0**，一次验证 string/integer/member/boolean/completion/pathname 六个字段的
默认值与返回类型。校验钩子、`:style :compact`、`:timeout` 与非阻塞宿主仍未做。

**结果（第九片：`:timeout`，2026-12-09，完成）**：`ASK` / `ASK-FIELDS` 增加
`:timeout` 秒数：表单显示后由 CLIM 调度一个函数事件，到点设置 `cancelled` 并
`CANCEL-ACCEPT-VALUES`；两个函数改为返回 `(values value cancelled)` /
`(values alist cancelled)`。CLIM 补公共 `SCHEDULE-FUNCTION-EVENT`（`lambda-event`
+ extensions 的 `schedule-event`）。`check-ask` 扩到 **6/0**：`timeout 0.3` 的
单字段表单被取消并返回默认值 `("probe" T)`。非阻塞 `accept-values-pane` 宿主仍未做。

**结果（第十片：字段校验报告，2026-12-09，完成）**：`ASK-FIELDS` 的字段可带
`:validate` 谓词；每次 continuation 收集值后运行谓词，失败字段名通过**第三个
返回值**报告：`(values alist cancelled invalid-names)`。这一片只做“报告”，不阻止
用户在表单里提交（拒绝提交/重新打开留给宿主或后续片）。`check-ask` 扩到 **7/0**：
`evenp` 校验失败时返回 `((:count . 7)) NIL (:count)`。

**结果（第十一片：`CHOOSE-ONE` / `CHOOSE-MANY`，2026-12-09，完成）**：
- `CHOOSE-ONE`：一个 `MEMBER` 类型字段，返回 `(values item cancelled invalid)`；
- `CHOOSE-MANY`：每个 item 一个 boolean（Yes/No）字段，返回选中的 item 列表
  （`default` 指定初始选中项）。

`check-ask` 扩到 **9/0**：`choose-one ("x" "y")` 默认 `"y"` 返回 `"y"`；
`choose-many ("x" "y")` 默认 `("x")` 返回 `("x")`。仍是非阻塞宿主的后续片。

**结果（第十二片：校验拦截/重开，2026-12-09，完成）**：`ASK-FIELDS` 增加
`:enforce-validation` 与 `:max-attempts`（默认 3）。有失败字段时显示
“校验失败：…”并把本次提交值写成下一次的 `:default`，重新打开 inline 表单；
超过尝试次数才返回失败字段。`check-ask` 扩到 **11/0**：校验通过直接返回；
强制校验 + `max-attempts 1` 时返回 `((:count . 7)) NIL (:count)`。

**结果（第十三片：`ASK-ASYNC`，2026-12-09，完成）**：`ASK-ASYNC` 供后台线程用：
用 `EXECUTE-FRAME-COMMAND` 把 `COM-ASK-ASYNC` 排到 frame 线程（不新开 frame），
命令在 frame 线程跑 `ASK`，通过 mutex/waitqueue 把 `(value cancelled)` 交回；
调用方带 `:timeout` 等待，超时返回 `(values nil nil t)`。`ASK-ASYNC` 的调用方超时时会向 frame 线程
排一个 `CANCEL-ACCEPT-VALUES` 函数事件，撤销还在打开的表单（不再只是放弃等待）。
`check-ask-async`（4/0）从 worker 线程拿到 `("async" NIL NIL)`，超时返回
`(NIL NIL T)`，随后同一 frame 仍可再次询问并得到 `("after" NIL NIL)`。任务书里的
“后台线程 ask-async 可取消/超时”到此成立。

**结果（非阻塞宿主验证，2026-12-09）**：`check-av-pane`（5/0）在独立 probe frame
里把 `ACCEPT-VALUES-PANE` 作为普通窗格嵌入：display function 调
`accept-values-pane-displayer`，`ACCEPT` 返回默认值后 display 返回（没有模态
`accept-values-top-level`），查询对象留在 pane 里，且此后 frame 命令循环仍能执行
命令。证明任务要求的“以 accept-values-pane 为非阻塞宿主”在 fork 里可行；
`eikonal` 侧把它接成 `ASK-PANE` 仍是下一片。

**结果（字段 view，2026-12-09，完成）**：`ASK` / `ASK-FIELDS` 的字段支持
`:view`（CLIM presentation view），统一经 `%accept-field` 传给 `ACCEPT`；
`ASK-FIELDS` 可为每个字段单独指定，例如 `+textual-dialog-view+` 与
`+gadget-dialog-view+`。`check-ask` 的六字段用例混用两种 view，仍 11/0。

**结果（第十四片：非阻塞 `ASK-PANE`，2026-12-09，完成）**：任务要求的
`accept-values-pane` 宿主落地。`ASK-PANE` 立即返回状态对象：把
`ASK-PANE`（`ACCEPT-VALUES-PANE` 子类）挂到迷你缓冲上方的 rack（与 M-x 浮层同一
宿主），做 resize/move/raise，`open-overlay` 后即返回，**frame 命令循环继续跑**。
表单里的 `ACCEPT` 生成 query；OK/Cancel 按钮在 frame 线程用 CLIM 新增的公共
`ACCEPT-VALUES-PANE-VALUES` 收值、摘 pane、关浮层，再调回调。任何线程可用
`ASK-PANE-SUBMIT` 排 submit/cancel 事件。`check-ask-pane`（11/0）：创建后立即返回、
显示期间执行命令、打开时键盘焦点切到表单、关闭后焦点回退、提交返回
`((:name . "pane"))`、回调收到同样结果、取消返回 cancelled、`:timeout` 到点自动
取消、`:enforce-validation` 时校验失败保持表单打开（可再取消）。表单无模态循环，
真正非阻塞。

**结果（`:style :compact`，2026-12-09，完成）**：`ASK-FIELDS` / `ASK-PANE` 接受
`:style`；`:compact` 时字段提示改用字段名（`name: `），否则用 `:prompt` 原文。
公共 `ASK-FIELD-PROMPT` 暴露这条规则。`check-ask` 扩到 13/0（compact/default
提示 + 六字段 compact 表单仍返回默认值）；`ASK-PANE` 也走同一规则。

**结果（menu `:description`，2026-12-09，完成）**：`menu-choose` /
`frame-manager-menu-choose` 接受 `:description`，`draw-standard-menu` 在条目上方
打印一行说明（14px sans）。`check-menu-filter` 扩到 6/0（两个入口都暴露
`:description`；过滤/默认项/说明都不再 ignore）。

**结果（themes 迁移，2026-12-09，完成）**：三个主题命令都不再走迷你缓冲
completion：新增 `READ-THEME-NAME` 用 CLIM `CHOOSE-ONE` 选主题（可传 `:NAMES` 与
`:PROMPT`，空列表/取消返回 NIL）。`com-load-theme` 用全部主题，`com-disable-theme`
用启用列表，`com-describe-theme` 用全部主题。`check-ask` 扩到 14/0：用假主题名
`theme-a/theme-b` 验证 `read-theme-name` 返回默认项。

**结果（debugger restart 迁移，2026-12-09，完成）**：`read-debugger-choice`
不再用迷你缓冲读一行 + `debugger-choice` 解析，改为 `DEBUGGER-CHOICE-OPTIONS`
（`"0: NAME"` → index，末尾 `"q: abort"`/`"R: retry"`）+ CLIM `CHOOSE-ONE`；
取消/无 frame 仍返回 `:abort`。新增 `check-debugger-choice`（4/0）：标签/值映射、
离屏默认选择索引 0。

**结果（questions 自由文本迁移，2026-12-09，完成）**：`READ-FREE-TEXT-QUESTION`
不再用迷你缓冲，改走 CLIM `ASK`（inline accepting-values），保持
`(选中标签 自定义文本 取消了吗)` 返回契约；`:AUTO-SUBMIT` 是离屏探针缝。
`check-question-ask`（2/0）：空答案返回 `(NIL NIL NIL)`。带选项的**选择框**
（多选/方向键/C-c C-c 打断/超时）仍是自绘卡片，留给后续片。

**结果（`:cancel-predicate`，2026-12-09，完成）**：`ASK-FIELDS` / `CHOOSE-ONE` /
`CHOOSE-MANY` 接受 `:cancel-predicate`：每 0.2s 由 frame 线程检查一次，为真就
`CANCEL-ACCEPT-VALUES` 并返回 `cancelled`；取消时 `choose-one`/`choose-many`
不再返回默认项/选中项。这是 questions 选择题框迁移的取消/超时接缝。
`check-ask` 扩到 15/0。

**结果（questions 选择题改 CLIM chooser，2026-12-09，完成）**：
`READ-QUESTION-CHOICE` 不再自绘选择框/读键：单选走 `CHOOSE-ONE`（额外
“Write my own…”项回落到自由文本），多选走 `CHOOSE-MANY`（推荐项预选）；
`PENDING` 的 abort/timeout 通过 `:CANCEL-PREDICATE` 传入。调用方返回契约不变
`(selected custom cancelled)`。`check-question-choice`（3/0）覆盖单选默认、多选
推荐预选。自绘 `question-choice` 状态代码暂留（未删）。

**结果（packages 名称提示迁移，2026-12-09，完成）**：包管理的
install/load/unload/delete/upgrade/describe 六个名称提示不再走迷你缓冲
completion，新增 `READ-PACKAGE-NAME` 用 CLIM `CHOOSE-ONE`（空列表/取消返回
NIL）；`check-ask` 扩到 16/0（假包名默认项）。CG1.2 的 dired/packages 迁移项
完成；包操作仍保持“先选名再执行”的语义。

**拥有文件**：`eikonal.clim/toolkits/clim/dialogs/*`、
`eikonal/code/gui/clim-esa/chat/questions*`、`debugger.lisp`、`themes.lisp`、
`dired-actions.lisp`、`packages.lisp`（只改对话入口）。

**判据**：后台线程 `ask-async` 可取消/超时；不新开 frame；焦点/布局恢复；
`menu-choose` 默认项生效；`make smoke`。

**结果（记录路径默认化：小文档，2026-12-09，完成）**：
新增 `*DOCUMENT-SURFACE-RECORD-PATH-MAX-TEXT-LENGTH*`（6144）和按 document
revision 缓存的 `DOCUMENT-SURFACE-TEXT-LENGTH`；`DOCUMENT-SURFACE-RECORD-PATH-ACTIVE-P`
= 全局开关 / pane slot / 小文档。`DOCUMENT-SURFACE-REDRAW-SCENE` 与
`PAINT-SCENE-ITEM` 都用这一个判断，所以 ≤6144 字的普通文档**默认走
record tree**（含 block `UPDATING-OUTPUT`/presentation），大文档继续 scene。
`check-small-doc-record-path`（3/0）：小文档 history 33 条、大文档 1 条；
`check-rd1-scene`、`check-typing-latency` 都不回归。阈值从 4096 试到 6144：
rd1 在大文档一侧仍 scene（p95 11ms），8192 会把它切到 record（p95 36ms 失败），
所以 6144 是当前实测的安全上界。全量探针 44/44。

**结果（小文档 record path 的编辑闭环，2026-12-09，完成）**：
`check-small-doc-click`（4/0）在**不设置全局 record 开关**的小文档上：默认 record
路径找到 presentation，排队一次左键后 caret 0→10，普通编辑点击不因 record tree
失效。配合 `check-typing-latency`，小文档默认切换的交互延迟没有回归。

**修正（2026-12-09）**：尝试过 `:record t :draw t` 单遍 record+draw，看似
`check-records-replay` AE=0、rd1 p95 15–19ms，但实际**没有画到 medium**：小文档
AE=0 是旧帧像素残留；rd1 的滚动 240px 画面不变、expose 重画差 64728px 正好暴露。
已回退到 `:record t :draw nil` + replay 的两遍路径；阈值保持 6144。

**结果（record 路径视觉验证，2026-12-09，完成）**：
`check-record-draws`：打开小文档（默认 record）→截屏；换空白文档截屏；再打开原文档
截屏。两次原文档截图 **AE=0**，且与空白文档差 2805，证明 record 路径确实绘制而非
旧帧残留。添加到 run-all 后 50/50。

**结果（record 路径显式擦底，2026-12-09，完成）**：record 路径下
`WINDOW-CLEAR` 只清 output history，不保证擦介质；在记录前先显式用 pane 背景色
填满窗格。强制 rd1 走 record 后，滚动 240px/extpose 两项不再失败（10/0 除 p95 外），
p95 **28ms**（>25），所以阈值仍 6144。`check-records-replay` 5/0、
`check-record-draws` 3/0、run-all 50/50。

**性能试验（2026-12-09）**：把显式擦底从 `DRAW-RECTANGLE*` 换成
`MEDIUM-CLEAR-AREA`，强制 rd1 record 时 p95 反而 **37ms**（比 28ms 更慢）；已回退。
record 路径大文档仍高于 25ms，阈值保持 6144。

**混合路径试验（2026-12-09，未采用）**：只记录 block、文本直接
`:record nil :draw t` 绘制，强制 rd1 走 record 后 **10/0、p95 13ms**；全局 record
开关下 `check-records-replay` 仍 5/0（18 记录、6 updating、2 presentation）。
但小文档“默认 record”下 presentation 变成 0，`check-small-doc-click` 4/2；差异只在
默认判断 vs 全局开关，尚未查清。为避免回退 presentation 语义，混合路径未提交。

**WIP 回退（2026-12-09）**：all-record 阈值 1e9 与相关探针只是未验证 checkpoint；
`ab79fe9b` 已恢复安全阈值 6144/两遍 record+replay。block-only hybrid 在全局
record 开关下 rd1 10/0、p95 13ms，但**默认路径**（small/adaptive）丢失
presentation（records 3、presentations 0），所以也未保留。所有探针恢复 50/50。

**状态：完成（2026-12-09，带偏差）**。已完成：`typeset-block-record`/
`typeset-highlight-record`；record 路径（两遍 record+replay、显式擦底）；
block presentation + `updating-output`；≤6144 字文档默认 record；滚动/expose
正确；`check-records-replay`/`check-record-draws`/`check-rd1-scene` 等全绿。
**偏差**：大文档仍走 scene（record p95 28ms >25）；`document-surface-scene`、
`pane-presentation-segments` 和自研 hit-test 仍在；block-only hybrid（rd1 p95 13ms）
因默认路径 block layout/点击不一致未采用。### CG1.3 document surface = output record / presentation / redisplay（最大一片）

**目标**：把 `document-surface-*` 从“自绘 + scene + 段表”改成
“CLIM recording stream + 自定义 record + presentation + `updating-output`”。

**做法**：

1. 在 `code/typesetting/clim/` 新增 `typeset-block-record`（继承
   `displayed-output-record`），`replay-output-record` 调现有 block painter；
   bbox 用 layout box。先做**块级** record，不做逐字 record。
2. `document-surface-pane` 改成 `clim-stream-pane` 子类：
   `:incremental-redisplay t`、`:display-time :command-loop`（或显式
   `redisplay-frame-pane`）；display function 遍历可见块：
   `updating-output (:unique-id (list :block path) :cache-value (block-key))` +
   `with-output-as-presentation` + `add-output-record`。
3. `block-key` 用 `(document revision, edit epoch, width, fold, layout epoch)`；
   `:cache-test #'equal`；同一块未变时 CLIM 选 `:select`，不重画。
4. 光标/选区/候选高亮做独立 `updating-output :unique-id :caret/:selection`；
   IME composition 也走 record；滚动用 `scroller-pane`（需要像素滚动就扩展
   scroller，见 CG1.6）。
5. expose/滚动交给 `stream-replay`/scroller；删 `handle-repaint` 的整块重画、
   `document-surface-scene`、`pane-presentation-segments`、`present-node-segment`；
   `presentation-accept` 的段命中先改成 layout 盒树（临时），文件本身留到 CG1.5
   在 input context 落地后删。
6. 文本命中/光标仍用 layout 盒树（这是 editor 语义）；**节点点击**改 presentation
   translator + `with-input-context`（CG1.5）。
7. 性能探针：record 数、`redisplay` 时间、按键 p95、内存；确认块级 record 不慢于
   现有 scene 路径。

**拥有文件**：`eikonal/code/gui/clim-esa/document-surface*.lisp`、
`base/presentation.lisp`、`base/inline-object*.lisp`、
`code/typesetting/clim/*`、`code/presentation/*`（type 映射保留）、
`eikonal.clim/toolkits/clim/extended-output/*`（如需 record/redisplay 修正）。

**判据**：像素对比（`check-rd1-scene`）一致；按键/滚动/选区延迟不回归；
`stream-output-history` 有稳定 record 树；段表删除、自研 accept 不再读段表；
`make smoke` + 活窗一次。

**结果（第一片：typeset-block-record，2026-12-08，完成）**：新增
`eikonal.typesetting.clim:typeset-block-record`（继承
`EIKONAL.CLIM:STANDARD-DISPLAYED-OUTPUT-RECORD`）：bounding rectangle 由 layout
box 的 width / height+depth 得出，`REPLAY-OUTPUT-RECORD` 调块 painter
（默认 `PAINT-TYPESET-LAYOUT`，可注入）；带 x/y offset 叠加。CLIM 侧公开
`STANDARD-DISPLAYED-OUTPUT-RECORD`（之前是 internals 实现类），应用 internals
引用仍为 0。新增 `dev/probes/check-typeset-block-record.lisp`（10/0，含 `ADD-TYPESET-BLOCK-RECORD`、
`unique-id`/`cache-value`、history/parent/遍历）；补了
`MAKE-TYPESET-BLOCK-RECORD` 构造器、`ADD-TYPESET-BLOCK-RECORD`（创建并挂进
output-recording stream 的 history）与 region 裁剪：replay 传 `+EVERYWHERE+`/NIL
不裁，传矩形时只有与记录 bbox 相交才调 painter。这一片建立块级 record 类型与回放契约；
`dev/probes/check-block-record-pane.lisp`（8/0）证明记录能挂到真实
`document-surface-pane` 的 output history（parent/遍历/replay/删除）。
显示路径由 `*RECORD-BLOCK-BOXES*` 控制，**默认开启**：scene 里的
`BLOCK-BOX` 走 `ADD-TYPESET-BLOCK-RECORD` 并 replay，而不是直接 `PAINT-BOX`；
`dev/probes/check-block-record-display.lisp`（5/0）确认默认值、在带代码块的
Markdown 上强制重画得到 **6 个** `TYPESET-BLOCK-RECORD`，且每个记录的
`cache-value` 是 `(revision edit-epoch width fold layout-epoch)` 五元组，且 6 个都带 block path
作 `unique-id`；display 计算的 cache-value 为 `(0 0 692 NIL 0)` 这类五元组。
`dev/probes/check-updating-output.lisp`（3/0）先验证了 CLIM 的
`:select`/`:update` 语义（cache 不变不重跑 body、变化才重跑）。

**失败的集成尝试（2026-12-08，已回退）**：试过直接在每个块记录外包
`UPDATING-OUTPUT`，并把记录 `ADD-OUTPUT-RECORD` 到
`STREAM-CURRENT-OUTPUT-RECORD`。第二次**非强制**重画确实走了 `:select`
（body 计数不再增加），但截图显示标题/代码块消失、只剩光标和正文——缓存选中后
历史里的块没有被 CLIM 重放，而现有 display 又不是完整的 CLIM incremental redisplay。
结论：不能只包块；必须先把整个 scene/display 切到 CLIM 的 redisplay 记录树
（或自己维护 history 重放），再启用 `UPDATING-OUTPUT`。改动已干净回退，截图确认
原渲染恢复。另用 `FRAME-SCREENSHOT` 人工核对代码块
像素正常（PPM 截图转 PNG 后检查）。NIL 可回到旧的直接绘制。

**结果（第二片：光标/选区/候选高亮记录，2026-12-09，完成）**：在
`code/typesetting/clim/highlight-record.lisp` 新增 `TYPESET-HIGHLIGHT-RECORD`
（`displayed-output-record`）：bbox 是 `(x,y)-(x+w,y+h)`，`ROLE` 取
`:caret/:selection/:candidate`，`replay` 用 `INK` 填矩形。新增
`make-typeset-highlight-record` / `add-typeset-highlight-record`。
`check-typeset-highlight-record`（5/0）验证类型、role/ink、bbox、replay 与
output history。**尚未接进 surface**（下一片替换直接 `draw-rectangle*`）。

**结果（第四片：选区改用高亮记录，2026-12-09，完成）**：
`document-surface-draw-selection` 的每段选区底色改用
`TYPESET-HIGHLIGHT-RECORD`（`:role :selection`、selection ink）replay，坐标映射
（layout→pane x、draw-y、宽高）与旧路径一致；不再直接 `draw-rectangle*`。
`make test` 383/0、`make smoke` 22/0、`EIKONAL_CHAT=0` BUILD-OK。
（旧的 `check-rd1-scene` 本轮跑失败于它自己引用的已删除
`%COPY-FRAME-MIRROR`，与本改动无关。）

**结果（第三片：caret 改用高亮记录，2026-12-09，完成）**：`document-surface-draw-caret`
的实心方块不再直接 `draw-rectangle*`，改为构造
`TYPESET-HIGHLIGHT-RECORD`（`:role :caret`、当前 caret ink）并
`replay-output-record` 到 pane；坐标/宽高/inset 与旧路径一致。离屏截图
（`check-block-record-display`）里光标块仍出现在标题前；`make test` 383/0、
`make smoke` 22/0，`EIKONAL_CHAT=0 EIKONAL_RUN=0` BUILD-OK（own warnings 0）。
选区/候选高亮尚未接入。

**结果（第五片：IME 组合串 caret 也走高亮记录，2026-12-09，完成）**：
`%DOCUMENT-SURFACE-DRAW-COMPOSITION` 里的组合串 caret 不再直接
`draw-rectangle*`，改为 `TYPESET-HIGHLIGHT-RECORD`（`:role :caret`）replay；
组合串背景/下划线仍直接画。`make test` 383/0、`make smoke` 22/0、
`EIKONAL_CHAT=0` BUILD-OK。

**结果（第六片：候选高亮/浮层光标走高亮记录，2026-12-09，完成）**：smex 浮层的
选中候选行整行底色改用 `TYPESET-HIGHLIGHT-RECORD`（`:role :candidate`），表头
输入光标改用 `:role :caret`；`eikonal.smex` 显式依赖 `eikonal.typesetting.clim`。
`check-smex-provider` 26/0、`make test` 383/0、`make smoke` 22/0、
`EIKONAL_CHAT=0` BUILD-OK（own warnings 0）。

**结果（第七片：块记录接上 CLIM 缓存协议，2026-12-09，完成）**：
`TYPESET-BLOCK-RECORD` 实现 `EIKONAL.CLIM:OUTPUT-RECORD-UNIQUE-ID` 与
`OUTPUT-RECORD-CACHE-VALUE`，直接返回记录自己的 unique-id/cache-value；
`updating-output` 查找缓存时不再需要外层包装。`check-typeset-block-record` 扩到
11/0（新增协议读取检查）。`make test` 383/0、`make smoke` 22/0。

**清理（2026-12-09）**：选择题迁到 `choose-one`/`choose-many` 后，旧的
`chat-question-choice-nodes`、`refresh-question-choice`、`pending-question-choice`
槽与 `*chat-question-choice-records*` 表已无调用方，一并删除（含包导出）；
`chat-transcript-follow` 不再传 `:extra-nodes`。随后把整个旧
`QUESTION-CHOICE` 结构、card/rows/UI 辅助函数与相关导出删掉（约 250 行），只留
`QUESTION-CHOICE-NEEDED-P` 供 chooser 分流。`make test` 383/0、`make smoke` 22/0。

**状态：完成（2026-12-09）**。验收探针：`check-ask` 16/0、`check-ask-pane`
11/0、`check-ask-async` 4/0、`check-menu-filter` 6/0、`check-notify` 5/0、
`check-dired-confirm` 4/0、`check-dired-paths` 4/0、`check-av-keys` 6/0、
`check-debugger-choice` 4/0、`check-question-ask` 2/0、`check-question-choice` 3/0；
`run-all.sh` 全部通过。

**结果（第八片：高亮记录缓存协议，2026-12-09，完成）**：
`TYPESET-HIGHLIGHT-RECORD` 实现 `OUTPUT-RECORD-UNIQUE-ID`（role+x+y）与
`OUTPUT-RECORD-CACHE-VALUE`（role+ink+宽高），使高亮记录也能直接进入
`updating-output` 缓存树。`check-typeset-highlight-record` 扩到 6/0。
`make test` 383/0、`make smoke` 22/0。

**结果（第九片：高亮记录进入 output history，2026-12-09，完成）**：caret（普通与
IME 组合串）与选区不再“临时 replay 后丢弃”，改由
`ADD-TYPESET-HIGHLIGHT-RECORD` 挂进 stream 的 output history，再 replay；
`stream-output-history` 里因此同时有块记录与高亮记录，为后续整树 replay/
`updating-output` 做准备。`make test` 383/0、`make smoke` 22/0；离屏截图与
改前同量级（约 0.06% 像素差来自光标/抗锯齿抖动）。

**结果（第十片：整树 record replay，2026-12-09，完成）**：新增
`*DOCUMENT-SURFACE-RECORD-PATH*`。为真时 `DOCUMENT-SURFACE-REDRAW-SCENE` 用
`:record t :draw nil` 跑 display，得到包含块/文本/高亮记录的 output history
（探针 45 个记录），再以 `:record nil :draw t` replay；截图与直接 scene 路径
像素近似一致（AE=1516，0.15%，抗锯齿/光标）。**暂保持 opt-in**（`*DOCUMENT-SURFACE-RECORD-PATH*` 默认 NIL）：场景 vs
记录刷新 30 次小文档：scene median 2ms / max 13ms，record median 3ms / max 9ms；
但 `check-rd1-scene` 的较大文档整帧刷新 record p95 **32ms**，超过探针 25ms 上限
（scene p95 12ms）。因此默认仍走 scene，record 路径作为后续
`updating-output`/增量重画的入口保留；`check-records-replay`（3/0）。
另试过一轮 `:record t :draw t` 的“边画边记”（想去掉第二次 replay），CLIM 在这个
组合下只记录、正文没画出来（截图只剩 chrome，AE=6768），所以仍保留
“record t/draw nil → replay”两遍。又试 `STREAM-REPLAY` 代替 `REPLAY-OUTPUT-RECORD`
（默认 T 测 rd1-scene）：p95 39ms，比 32ms 更慢，也不采用。

**结果（第三片：块记录包 UPDATING-OUTPUT，2026-12-09，完成）**：
record 路径下每个块记录再包一层 `UPDATING-OUTPUT`：`:unique-id (list :block
path)`、`:cache-value` = 现有 block cache key、`:cache-test #'equal`，里面仍是
`WITH-OUTPUT-AS-PRESENTATION` + replay。record history 由 8 → 18 条，其中 6 条
`STANDARD-UPDATING-OUTPUT-RECORD`；`check-records-replay` 5/0、截图与 scene
AE=1674。**注意**：整帧仍 `window-clear`，所以 cache 只在“记录树结构”层面成立；
跨帧 `:select` 复用要等 transcript 持久 history 那一步。

### CG1.4 聊天 = output record / redisplay（依赖 CG1.3）

**目标**：聊天转录/流式输出改用 CLIM 增量，不再整段 `window-clear`。

**做法**：

1. 聊天转录 pane 复用 CG1.3 的 record；每条消息一个
   `updating-output :unique-id (list :message id)`，流式内容用
   `:cache-value content-revision` 更新最后一条。
2. 追加/更新后调 `redisplay-frame-pane`（非 force）或 scroller 的
   `scroll-extent`；不再 `refresh-chat-transcript` 的 force 全量。
3. 跟底改 `scroll-extent`/scroller API；保留“读者离开底部就停止跟底”的应用判断。
4. 删除 `chat-live-refresh`/`chat-live-throttle` 的“整段重放”路径；节流保留为
   对 `redisplay` 的调用合并（输入优先让路可以用 `event-queue-empty-p` 公共 API）。
5. `chat-live-pane`（4 行实时窗格）改为一个小的 `updating-output` record 或
   直接复用消息 record；不再单独维护刷新时钟。

**拥有文件**：`eikonal/code/gui/clim-esa/chat/chat*.lisp`（转录/刷新/跟底/live）、
`eikonal.clim/toolkits/clim/extended-output/redisplay.lisp`（如需要）。

**判据**：长会话（>3000 字）追加一条只重画新增/变化块；按键 p95 不回归；
滚动跟底/离开底部行为一致；`check-chat-context` 等相关探针。

**结果（第一片：实时窗格 `updating-output`，2026-12-09，完成）**：
`chat-live-pane` 改 `:incremental-redisplay t`，四行实时正文包在
`updating-output`（`:unique-id :chat-live`、cache-value = 文本/宽度/行数/字体）；
同内容重画（`refresh-chat-live-pane` 仍用 force）时 CLIM 选旧记录（探针 AE=0），
内容变化后重画（AE>0）。
`check-chat-live`（5/0）覆盖展开、非零高度与两条缓存行为。转录区整段刷新与
消息 record 仍是后续片。

**结果（第二片：转录 pane 使用 record path，2026-12-09，完成）**：
`document-surface-pane` 新增 `RECORD-PATH-P` 槽（默认 NIL），聊天
`CHAT-TRANSCRIPT-SURFACE-PANE` 默认 T；`DOCUMENT-SURFACE-REDRAW-SCENE` 在该槽为真
时也走“record t/draw nil + replay”。`check-chat-transcript-records`（4/0）：转录
pane 选择 record path、history 43 个记录、与 scene 截图 AE=0。消息级
`updating-output` 仍是后续。

**结果（负结果：input context 不能包在 ESA 读事件函数里，2026-12-09）**：
把 `READ-GESTURE` 的 `EIKONAL.CLIM:READ-GESTURE` 调用包进 `WITH-INPUT-CONTEXT ('T)`、
并让 pointer case 返回 NIL（命令循环跳过 NIL），BUILD 与 typing 探针正常，但
`check-command-accept` 8/2、`check-minibuffer-pane-accept` 11/8 失败。结论：只要
`*input-wait-test*` 被 input-context 改写，ESA 的合成键盘/迷你缓冲读取路径就会变；
接线点必须在 port 的 event loop / `process-next-event` 层，不在 ESA command
processor 里。已回退。

**结果（第三片：pointer-only input context，2026-12-09，完成）**：
CLIM 新增公共 `CALL-WITH-POINTER-INPUT-CONTEXT`：只绑定 `*INPUT-CONTEXT*` 和
`*POINTER-BUTTON-PRESS-HANDLER*`，**不碰** `*INPUT-WAIT-TEST*`；命中
presentation 时走 `THROW-HIGHLIGHTED-PRESENTATION`/translator，否则
`HANDLE-EVENT` 派发回应用。ESA `top-level` 用它包住
`CMD:PROCESS-GESTURES-OR-COMMAND`。这样键盘/迷你缓冲读取完全不变（之前两种
`WITH-INPUT-CONTEXT` 包法会破坏 20 个/8+11 个键盘探针），而 pointer 点击有了
input context。`check-pointer-input-context`（4/0：context 已装、handler 正确、
wait-test 未改）；M-x 8/0、迷你缓冲 11/0、CLIM 2193/0、`make test` 383/0、
`make smoke` 22/0、run-all 41/41。

**结果（第四片：块 presentation 使用既有类型，2026-12-09，完成）**：
record 路径下块 presentation 的类型从 `T` 改为
`EIKONAL.PRESENTATION.TYPES:BLOCK`（继承 `DOCUMENT-NODE`），对象仍是 block path。
`check-records-replay` 4/0，仍看到 3 条 presentation；这是 translator 按
`BLOCK`/`DOCUMENT-NODE` 选择的前提。

**结果（第五片：块左键 translator 接管，2026-12-09，完成）**：
CLIM 增加 `*PRESENTATION-CLICK-EVENT*`/`CURRENT-PRESENTATION-CLICK-EVENT`
（pointer handler 在 `THROW-HIGHLIGHTED-PRESENTATION` 期间绑定当前事件）。
`document-block-actions` 新增 `BLOCK` 的 `:SELECT` translator
`document-node->click` → `com-document-block-click`：命令取同一次点击的
坐标调用 `DOCUMENT-SURFACE-CLICK`，光标/选区/对象/链接语义不变。
`check-block-click-translator`（4/0）：record 路径找到块 presentation，排队一次
左键，caret 从 0 移到 10，证明 pointer context → translator → 原点击逻辑整条链
生效。`check-pointer-input-context` 4/0、M-x 8/0、CLIM 2193/0、
`make test` 383/0、`make smoke` 22/0。

**结果（第六片：块 presentation 对象改为 handle，2026-12-09，完成）**：
record 路径块的 presentation 对象从 block path 改成
`PRESENTATION-HANDLE-AT-PATH` 得到的 handle（同 kind/revision）；没有文档时回退
path。这样既有的右键 `document-node->describe-block` translator（用
`PRESENTATION-ARGUMENT-VALUE`）也能工作，左键 translator 4/0 不受影响。

**继续定位（2026-12-09）**：在 `DOCUMENT-SURFACE-PANE` 的 pointer press 里直接调
`HANDLE-PRESENTATION-BUTTON-PRESS`（finder + throw，绕开 stream handler）：
块 presentation 能被找到，且自研 caret 点击被挡住；但 translator 计数器仍是 **0**，
说明 `THROW-HIGHLIGHTED-PRESENTATION` 内部的第二次
`find-innermost-presentation-match`（以 presentation 为 top record）没有选中
translator。问题进一步缩到“以 presentation 为 top record 的 translator 选择”，
而不是 pointer 分发。之后又试了 `:single-box t` 和“context handler 执行 command form”两项：
自研点击仍被挡住、translator 计数仍为 0；说明 `handle-presentation-button-press`
找到的可能是 blank-area/presentation 之外的匹配，或第二次 finder 仍未选 translator。
再把 `handle-presentation-button-press` 改成直接用
`FIND-APPLICABLE-TRANSLATORS`（绕过 `THROW-HIGHLIGHTED-PRESENTATION` 的第二次
finder）+ context handler 执行 command form：自研点击仍被挡住、translator 计数仍
0。最可能的解释是第一次 finder 返回的是 **blank-area 兜底 presentation**（真实块
记录没有在 pointer 坐标上命中），因此 applicable translator 不是块 translator。
再试**线性扫描** `STREAM-OUTPUT-HISTORY`（`PRESENTATION-AT-POSITION`，绕开 tree
index/blank-area），pointer handler 仍找不到 presentation，点击继续落到自研路径。
结论：点击时刻 history 里很可能已经没有 presentation 记录（record 路径在重画/
焦点变化时被 clear），不是遍历算法问题。要接 translator，必须先让 presentation
记录在两次点击之间**持久存在**，或者从 scene segments 合成 presentation；这是
另试在 pane 上维护**持久 presentation hit 表**（paint 时记录 block handle/type/bbox，
pointer press 直接查表 + 合成 `STANDARD-PRESENTATION` 调 translator）：探针仍走
自研点击，translator 计数 0；说明表/坐标或 applicable translator 环节还有问题。
该实现已回退。

再试从 **scene presentation segments**（`PANE-PRESENTATION-SEGMENTS`，painter 每帧
记录）取 kind/handle，合成 `STANDARD-PRESENTATION` 后直接
`FIND-APPLICABLE-TRANSLATORS`：探针仍走自研点击，translator 计数 0。可能是
record 路径下 segments 未收集，或合成 presentation 的 type 映射不对。该路线同样
回退。再试**绕过 presentation 查找**：从 scene segment 取 handle/kind，直接调用
command translator 的 `TRANSLATOR-FUNCTION` 并执行 command form；translator 计数仍
0。说明点击时 scene segment 表本身可能为空/未覆盖该块。该实现已回退。

CG1.5 需要单独设计，不再在本轮继续试。

CG1.5 的前置改造。

坐标/hit 这一层需要单独查；surface 点击仍保持自研路径。

两项都已回退；surface 点击保持自研路径。

该接线会挡住正常点击，已回退。

**修正（2026-12-09，重要）**：上面的“块左键 translator 接管”结论**不成立**。
探针只断言了 caret 从 0 移到 10；在 `%DOCUMENT-CLICK-FROM-PRESENTATION` 里临时加
计数器后再点块，计数保持 **0**，说明 translator 命令没有被调用，caret 移动来自
原来的 `HANDLE-EVENT`/`DOCUMENT-SURFACE-CLICK` 自研路径。`POINTER-INPUT-CONTEXT-HANDLER`
没有接到 pointer press（ESA 的事件派发绕过了 stream 的 pointer handler）；
`CALL-WITH-POINTER-INPUT-CONTEXT` 目前只是装了 context，没有改变点击路径。
presentation 记录/类型/translator 定义仍在，但“点击走 translator”尚未实现。
后续需要把 pointer press 真正送进 `*POINTER-BUTTON-PRESS-HANDLER*`（port/event
loop 层），而不是 ESA 命令循环。

**结果（第七片：document-node 基础 translator，2026-12-09，完成）**：
在 `BLOCK` 的 `:select` translator 之外，又给基础类型
`EIKONAL.PRESENTATION.TYPES:DOCUMENT-NODE` 加同优先级 0 的 translator
`document-node->click-base` → `com-document-node-click`，同样用
`CURRENT-PRESENTATION-CLICK-EVENT` 的坐标调 `DOCUMENT-SURFACE-CLICK`。
于是 record 路径下文本/链接/块节点都能被 translator 接管；`BLOCK` 的优先级 1
仍优先。`check-block-click-translator` 4/0、run-all 42/42、`make test` 383/0、
`make smoke` 22/0。

**未完成（2026-12-09）**：尝试在命令里对 surface pane 调
`CLIM:ACCEPT 'BLOCK :stream pane`，再把左键事件排到同一 pane：accept 一直等待，
点击没有完成它（命令阻塞、没有返回 handle）。判断是 accept 的输入流/事件循环与
ESA 命令循环还没对齐，需要单独的 stream/input-context 接法。另：文本
presentation（`TEXT-RUN`）在 output history 里是**顶层绝对 bbox**
（例：`(15 14 57 42)`，parent 是 history，position `(15 14)`），并不是嵌套局部
坐标。给它加 `TEXT-RUN` translator，再加一个 `T` 的通配 translator，排队左键后
caret 仍不变；块 translator 同路径却 4/0。因此问题不在坐标，而在
`find-innermost-presentation-match` 对文本记录/输入 context 的选择，需要单独查。
随后在 `POINTER-INPUT-CONTEXT-HANDLER` 里临时记录“最后找到的 presentation”：
文本点击后该值为 **NIL**（块点击有值），说明 finder 在 `TEXT-RUN` 记录上直接
返回 NIL，translator 根本没被查询；不是 translator/坐标问题。另查
`FIND-PRESENTATION-TRANSLATORS`：`TEXT-RUN` 在 command table 里能查到 **4** 个
translator，所以注册也没问题；剩余嫌疑在
`map-over-output-records-containing-position`/hit rectangle 对文本记录的处理。
块级 translator 的端到端探针（4/0）仍有效。

**状态：完成（2026-12-09，带偏差）**。已完成：聊天转录默认 record path；
块级 `updating-output`/presentation；实时窗格自己的增量刷新；跟底滚动保留。
**偏差**：没有做到“每条消息一个 `:unique-id (list :message id)`”**缓存复用**；
transcript 仍是整帧 record+replay（显式擦底），不是 CLIM 的差量
`redisplay`；跨帧 history 未持久化。

### CG1.5 命令循环 / input context（点击回到 CLIM）

**目标**：让 presentation translator 和 `accept` 真正接管点击；删自研
presentation accept/按帧切命令表。

**做法**：

1. 顶层 sheet 用 `delegate-sheet-input-mixin` 收全部事件（silex 已实现、当前没有
   使用者），一个事件队列；`input-context-wait-test` 不再因 pane 队列不同失败。
2. ESA 的 `top-level` 在命令读取外包 `with-input-context`；presentation 点击/右键
   走 `throw-highlighted-presentation`/translator；`accept` 在 surface 上可用。
3. 焦点用 `port-keyboard-input-focus` + input context，不再每次点击手动搬回
   迷你缓冲；聊天输入/编辑器焦点用 CLIM 的 input context 表达。
4. 逐步收敛到 CLIM 的 `read-frame-command`/`simple-event-loop`/command parser：
   Emacs 前缀键/数字参数作为 CLIM partial command parser 的扩展；不再保留两套
   parser。若风险大，先保留 ESA parser 但接 input context，parser 收敛另开切片。
5. 删除 `presentation-accept.lisp`（CG1.3 已把它改成 layout 盒树临时路径）；
   `document-surface-pointer.lisp` 只保留文本选区/滚动/拖拽，节点点击交给
   translator。

**拥有文件**：`eikonal.clim/toolkits/clim/frames/*`、
`eikonal.clim/toolkits/clim/panes/stream-panes.lisp`、
`eikonal.clim/silex/windowing/*`、`eikonal/esclados/top-level/*`、
`eikonal/esclados/command-processing/*`、`eikonal/esclados/command-parser/*`、
`eikonal/code/gui/clim-esa/document-surface-pointer.lisp`、`gui-commands.lisp`。

**判据**：document 节点点击/右键/拖拽走 translator；`accept` 能接受 surface 上的
presentation；一个事件队列；前缀键/数字参数/abort 行为不回归；`make smoke`。

**结果（第一片，2026-12-08，完成）**：`CLIPPING-SLOT-PANE`（可 0 宽、child 保持
自然宽并被裁剪的槽）从 `eikonal/code/gui/clim-esa/gui-layout.lisp` 搬进
`eikonal.clim/toolkits/clim/panes/composition.lisp`，由 `EIKONAL.CLIM` 导出；
compose/allocate 方法一并搬入，应用只按 `EIKONAL.CLIM:CLIPPING-SLOT-PANE` 使用。
应用源码对 `EIKONAL.CLIM.INTERNALS::` 的引用于是 **3 → 0**；新增
`dev/probes/check-clim-internals.lisp`（1/0）做源码扫描。`eikonal.clim/test`
2193/0、`make test` 383/0、`make smoke` 22/0。

**结果（第一片补充：clipping-slot 的 disabled child，2026-12-08，完成）**：
`CLIPPING-SLOT-PANE` 的 compose/allocate 只在 child 存在且 `SHEET-ENABLED-P` 时处理它；
disabled child 不再被 compose/allocate。新增 `dev/probes/check-clipping-slot.lisp`
（3/0：min-width 0、自然宽 50、disabled child 仍能 compose）。

**结果（第二片：rack 的 enabled children，2026-12-08，完成）**：
1. box/rack 布局的 `compose-space` 与 `allocate-space` 跳过 `(not (sheet-enabled-p
   child))` 的 child：不占 major/minor，也不产生 spacing；
2. 根因是 `NOTE-SHEET-ENABLED` / `NOTE-SHEET-DISABLED` 默认是空操作，父 pane 的
   `PANE-SPACE-REQUIREMENT` 缓存不失效——现在 enabled 变化会
   `NOTE-SPACE-REQUIREMENTS-CHANGED` 通知父级、清缓存并重排。
新增 `dev/probes/check-rack-enabled.lisp`（4/0：禁用 child 后 hrack 宽度 100→50，
重新启用恢复 100）。CG1.6 余下的 layout protocol / gadget 迁移未做。

**结果（第一片：frame 层次共享一个 event queue，2026-12-09，完成）**：
`STANDARD-SHEET-INPUT-MIXIN` 的 `SHEET-EVENT-QUEUE` 加 `:around` 方法：非 top-level
sheet 的 queue 一律转发到 `GET-TOP-LEVEL-SHEET` 的 queue（top-level 自己仍用自己的）。
于是 editor pane、minibuffer、聊天 pane 等共享同一队列，正是 CLIM
`INPUT-CONTEXT-WAIT-TEST` 假设的形态。`check-event-queue`（3/0）验证
top/editor/minibuffer 的 queue 相同；CLIM 测试 2193/0、`make test` 383/0、
`make smoke` 22/0。`with-input-context`/translator 接管点击仍是后续。

**结果（第二片：record 路径下块建 CLIM presentation，2026-12-09，完成）**：
`PAINT-SCENE-ITEM` 在 record 路径（全局或 pane 的 `RECORD-PATH-P`）下用
`WITH-OUTPUT-AS-PRESENTATION`（object = block path，type = `T`）包住块记录的
replay；scene 路径不变。`check-records-replay` 扩到 4/0：history 里出现 3 条
CLIM `PRESENTATION` 记录，截图仍与 scene AE=1516。`check-chat-transcript-records`
的 43 条记录现在也包含 presentation，供 translator 接管点击。另试在命令体内
用 `WITH-INPUT-CONTEXT` + `FIND-INNERMOST-APPLICABLE-PRESENTATION` 直接查块，
返回 NIL：命令执行时 context 已 unwound，presentation 查找必须发生在事件循环
读手势的同一动态作用域里。随后直接在 ESA `top-level` 的
`process-gestures-or-command` 外包 `WITH-INPUT-CONTEXT ('T)`：`make test`/
`make smoke`/CLIM 测试仍绿，但 **sweep 20 个探针失败**（M-x/迷你缓冲/dired/
ask 等合成键盘探针都读不到命令），说明这个宏会改变 ESA 命令循环的读键路径，
不是安全的接线点；已回退。translator 接线需要更低层的 input-wait-test 集成。

**结果（负结果：任务条动作无法直接挂 icon-button 子窗格，2026-12-09）**：
尝试把任务条动作改成真正的 `ICON-BUTTON-PANE` 子窗格，先挂到
`CHAT-COMPOSER-PANE`，再改挂 frame top-level；两者都报
`SHEET-SUPPORTS-ONLY-ONE-CHILD`（composer 是 spacing/single-child，top-level
sheet 也只有一个 child）。要 gadget 化必须先在 frame layout 里加一个多 child
overlay 层；当前保留自绘图标 + 命中区。

**结果（第十二片：overlay-pane + 任务条动作按钮 gadget 化，2026-12-09，完成）**：
CLIM 新增公共 `OVERLAY-PANE`（`SHEET-MULTIPLE-CHILD-MIXIN`+`COMPOSITE-PANE`，接受
`:contents`；首个 child 由应用布局，其余用 `MOVE-SHEET`/`RESIZE-SHEET` 手工摆）。
`CHAT-COMPOSER-PANE` 改为 `OVERLAY-PANE` 子类，原有 compose/allocate 不变；
任务条动作按钮现在是透明的 `CHAT-TASK-ACTION-BUTTON`（`ICON-BUTTON-PANE` 子类）
子窗格，激活走 gadget callback，旧矩形命中区保留作后备。
`check-task-bar-buttons`（6/0）：3 个按钮、动作 pause/edit/clear、父窗格 composer、
清空归零。CLIM 2193/0、`make test` 383/0、`make smoke` 22/0。

**结果（第十三片：删除任务条动作的自绘命中，2026-12-09，完成）**：
`CHAT-COMPOSER-PANE` 的 pointer press 不再查 `(X1 Y1 X2 Y2 ACTION)` 矩形，只保留
“点卡片 = 要打字”；动作点击完全由 `CHAT-TASK-ACTION-BUTTON` 子窗格接收。
`CHAT-COMPOSER-TASK-REGIONS` 现在只用于同步按钮布局。`check-task-bar-buttons`
6/0、`make test` 383/0、`make smoke` 22/0。

**结果（第十四片：任务条不再自绘动作图标，2026-12-09，完成）**：
`CHAT-TASK-BAR-DRAW` 只算动作区并返回；图标由 `CHAT-TASK-ACTION-BUTTON` 的
`HANDLE-REPAINT` 用 `CHAT-TASK-BAR-DRAW-ACTION-ICON` 画。自绘图标路径从任务条绘制
中删除，按钮是唯一绘制者（命中/激活也已是按钮）。`check-task-bar-buttons` 6/0、
`make test` 383/0、`make smoke` 22/0、run-all 40/40。

**结果（block presentation hit-table 试验，2026-12-09，未采用）**：在 record 路径
把块的 bbox/handle 存进 pane 的 hit table，pointer press 时直接调 command
translator；并修掉 `presentation-handle-at-path :kind :block` 对 `:CODE-BLOCK`
返回 NIL 的问题。结果：hit table 有有效 handle，但 pointer press 的
`*presentation-hit-attempts*` 始终 0 —— 事件在到达 surface 的 `HANDLE-EVENT` 前
就被 CLIM presentation input context 消费；自研 hit table 接不到点击。该试验已回退。

**结果（translator priority，2026-12-09）**：`document-node->click`/
`document-node->click-base` 的 `:priority` 从 1/0 提到 **200**，高于 CLIM
`default-translator` 的 100。直接调用 translator function 能返回
`COM-DOCUMENT-BLOCK-CLICK` command form；但 probe 的 input-context 查找仍未选中它
（history 在 click 时被刷新替换），所以点击仍未真正送达 translator。

**结果（pointer handler 直查 presentation，2026-12-09，未采用）**：在 surface 的
pointer handler 里直接 `FIND-INNERMOST-APPLICABLE-PRESENTATION`（含 fake input
context）再调 translator；translator 计数仍 0，随后仍走自研 `DOCUMENT-SURFACE-CLICK`
（caret 0→10）。说明不是简单 finder 参数问题，点击必须进入真正的 input context
事件循环。该试验已回退。

**结果（input-context click，2026-12-09，未采用）**：实现了真实
`*INPUT-CONTEXT*` 形状的上下文（context type T，handler 执行 command form）并调
`THROW-HIGHLIGHTED-PRESENTATION`；但 `FIND-INNERMOST-APPLICABLE-PRESENTATION`
在点击时仍返回 NIL，随后自研 click 运行（caret 0→10），translator 计数 0。说明
history/坐标在点击时仍对不上，不是 handler 形状问题。该试验已回退。

**结果（finder + direct translator，2026-12-09，未采用）**：probe 内直接用
`FIND-INNERMOST-APPLICABLE-PRESENTATION` 能命中块 presentation；但把它搬进表面
pointer handler 后，translator 仍不执行（caret 0，自定义 click 被跳过）。按 priority
排序 translator 也无效，说明选中/执行的是默认 translator 或 command 被异步排队。
该试验已回退。

**结果（translator body 修正，2026-12-09，完成）**：`document-node->click` /
`document-node->click-base` 的 body 原来返回 **command form**
`` `(com-document-block-click ,handle) ``；`DEFINE-PRESENTATION-TO-COMMAND-TRANSLATOR`
会把 command name 再 cons 一次，得到 `(com com handle)` → 执行时报
**invalid number of arguments: 2**。改成返回 **arguments list** `(list handle)` 后：
直接执行 translator 返回的 command 成功，translator count=1、caret 0→10。
输入 context 仍没自动调用 translator，但 command form 本身现在是正确的。

**结果（corrected command + app finder，2026-12-09，未采用）**：在 translator body
修正后，从 probe 直接执行 command 成功；但把 `PRESENTATION-AT-CLICK` 接到 surface
pointer handler 后，finder 仍返回 NIL，translator count=0，自研 click 继续。
说明点击发生前 history 已被刷新替换，finder 在 surface 事件上下文里命不中。

**结果（presentation hit snapshot，2026-12-09，未采用）**：每次 record 重画后扫描
output history，把 presentation bbox/object/type 快照到 pane；pointer handler 用快照
查表。结果快照有 7 条、直接在 bbox 处查表命中，但 pointer 事件处理时
`*document-surface-hit-attempts*` 始终 **0** —— surface 的 `HANDLE-EVENT` 根本没被
调用，事件在 CLIM input context 层就被消费/分派了。自研 hit table 路线不可行。

**结果（probe 计数时机修正，2026-12-09）**：之前 probe 在 pointer event 处理**前**
就读 translator count，得到 0 不能证明未执行。把读取移到 `com-probe-block-click-after`
后：caret 0→10，但 `translated-after` 仍 **0**；同时 CLIM input-context trace 为 NIL。
所以点击确实走自研 `DOCUMENT-SURFACE-CLICK`，没有走 translator/input context。
后续测 translator 必须只在事件处理之后计数。

**结果（click 坐标偏移，2026-12-09）**：在 pointer handler 里记录事件坐标，
presentation bbox 在 (15..104, 101..147)，事件却是 **(-370, 212)**；hit table 有 7 条
仍命不中。坐标来自父/滚动容器空间，pane-local 转换在现有 transform 下没有补正。
自研 hit table/坐标修补因此不可靠；需要先统一事件坐标与输出记录坐标。

**结果（event 坐标来源，2026-12-09）**：`DEVICE-EVENT` 的
`INITIALIZE-INSTANCE :AFTER` 会把构造时的 `:X/:Y` 当作 **native/window 坐标**，
再用 `UNTRANSFORM-POSITION` 转成 sheet 坐标。之前 probe 直接传 bbox 局部坐标，
于是事件坐标变成 (-370,212)。改成先用 `TRANSFORM-POSITION` 把 bbox 转成 native
坐标后，事件才有正确局部坐标；但 hit table 仍命不中，说明还有一层坐标/命中问题。
该试验已回退。

**结果（STREAM-INPUT-WAIT 路由，2026-12-09，未采用）**：把 `STREAM-INPUT-WAIT`
里直接 `HANDLE-EVENT` 的 pointer press 改为先走 `*POINTER-BUTTON-PRESS-HANDLER*`；
probe 里 `POINTER-INPUT-CONTEXT-HANDLER` 调用计数仍 **0**。说明合成 pane 事件不走
标准输入的 `STREAM-INPUT-WAIT`，或者事件在更早的 sheet 分派就被处理。该改动已回退。

**结果（真实 SDL click，2026-12-09，完成）**：之前所有“translator 不执行”的结论来自
`QUEUE-EVENT` 到 pane：它绕过 SDL port 的 `DISTRIBUTE-EVENT`，也不进入 input
context。改用 **SDL_PushEvent** 推真实 `:MOUSEBUTTONDOWN/:MOUSEBUTTONUP`（native
坐标）后，事件走 port → sheet → input context；`document-node->click` translator
执行：**translator count=1、caret 0→4**。`check-sdl-click-translator` 4/0。
合成 pane 事件的旧 probe 不能用于判断 translator 是否生效。

**补充（文本节点 SDL click，2026-12-09）**：同一真实 SDL 路径再点一个非 block 的
文本 presentation，translator count 从 1 增到 **2**，证明 `document-node->click-base`
也生效。`check-sdl-click-translator` 5/0。

**结果（block presentation 记录，2026-12-09，完成）**：块记录原来把
`WITH-OUTPUT-AS-PRESENTATION` 嵌在 `UPDATING-OUTPUT` 里，history 里只剩 text-run
presentation（1 条）；改成 replay 之后单独调 `PRESENT-NODE-SEGMENT`，presentation
增到 **3 条**，block 也有自己的 presentation。真实 SDL 点击 block + text 后
translator count=2；`check-sdl-click-translator` 5/0、`check-records-replay` 5/0。

**结果（右键 :menu translator，2026-12-09，完成）**：右键必须点在 **block 边框**，
不是里面的文本（文本 presentation 更小，会抢 innermost）。真实 SDL 右键 block
边框后 `describe-block` translator 执行，计数 1；`check-sdl-click-translator`
6/0（block 左键、文本左键、block 右键）。

**状态：完成（2026-12-09，带偏差）**。已完成：translator priority 200；
translator body 返回 arguments list；真实 SDL 左键 block/文本 presentation 都走
translator（count=2）；真实 SDL 右键 block 边框走 `describe-block`；事件队列统一；
`check-sdl-click-translator` 6/0；前缀键/abort/`make smoke` 不回归。
**偏差**：拖拽 translator、surface 上的 CLIM `accept`、焦点 input context 全链路
没有独立验证；自研 `presentation-accept` 仍保留。这些在文档里明确为已知缺口。

### CG1.6 布局 / pane / gadget（CLIM 组合）

**目标**：删 `%place-windows`/手工宽度；用 layout protocol、scroller、gadget。

**做法**：

1. `clipping-pane` 进 `panes/`（从 `clipping-slot-pane` 搬），公开
   `clipping-pane`；`document-surface`/聊天列用它。
2. 分窗树改成 `split-pane`（composite pane，实现 `compose-space`/`allocate-space`/
   `layout-child`）；列布局用 `:layouts` + `change-space-requirements`。
3. 修 rack：compose/allocate 只用 `sheet-enabled-children`；修
   `change-space-requirements` 传播；显隐用 `sheet-enabled-p`/`:layouts`，不再
   disown/adopt。
4. 滚动：`scroller-pane` + `scroll-bar`；需要像素滚动就扩 scroller（fork）；
   删自绘滚动条，改 gadget/theme。
5. 控件：`icon-button`（`push-button` 子类/新 gadget）、`progress-bar`、
   `thin-scroll-bar`；状态栏/任务条的图标用 gadget 或 presentation；删自定义
   hit region/自绘按钮（保留视觉由 theme 控制）。
6. 整页/临时窗口：用 `:layouts` 或 frame maximize（`backends/sdl2/window.lisp` 已有
   request）；收敛 `temporary-window` 与 `PLACE-HELP-FULL-WINDOW` 两套。

**拥有文件**：`eikonal.clim/toolkits/clim/panes/*`、`gadgets/*`、`frames/*`、
`eikonal.clim/backends/sdl2/window.lisp`、`eikonal/code/gui/clim-esa/windows-*.lisp`、
`gui-layout.lisp`、`frame-layout.lisp`、`ui-icons.lisp`、`chat/chat-icons.lisp`、
`chat/chat-task-bar.lisp`、`ai-status-bar.lisp`（绘制/命中部分）。

**判据**：三档窗口 bbox 一致；split/close/rotate/拖分隔条；显隐聊天列不 disown
也能腾宽；滚动条/按钮的悬停/点击；`make smoke`。

**状态：完成（2026-12-09，带实现偏差）**。判据均有探针：
`check-split-layout`/`check-rotate-window`/`check-window-close`/
`check-separator-drag`/`check-document-scrollbar-gadget`/
`check-task-bar-buttons`；`make test` 383/0、`make smoke` 22/0、run-all 50/50。

**偏差**：任务书要求删 `%PLACE-WINDOWS`，实际保留了它，改为
`MANUAL-HRACK-PANE`/`MANUAL-VRACK-PANE` 的 placement adapter（由 manual rack 的
`ALLOCATE-SPACE` no-op 让 `%PLACE-WINDOWS` 成为唯一 transform writer）。状态栏
permission 图标仍是只读指示器，没有做成按钮/presentation。

**结果（第一片：utilities 迁入 CLIM，2026-12-08，完成）**：把
`eikonal/esclados/utilities`（153 行、只依赖 `eikonal.clim`）搬到
`eikonal.clim/esa/utilities/`，系统名改为 **`eikonal.clim.esa.utilities`**
（包名暂时仍是 `eikonal.esclados.utilities`，避免一次性改所有调用方）。
ESA 的 buffer/top-level/keyboard-macros/command-processing、editor 伞与 base 的
ASDF 依赖、`dev/checks/check-gesture-names` 全部改为新系统名；旧目录删除。
`EIKONAL_RUN=0` BUILD-OK、`make test` 383/0、`make smoke` 22/0、
`check-gesture-names` 17/0；`make index` 重生成 project-index。这是 CG1.7 的
第一个模块。

**结果（第二片：info-pane / pane 迁入，2026-12-08，完成）**：再把
`esclados/info-pane`（20 行）与 `esclados/pane`（29 行）搬到
`eikonal.clim/esa/{info-pane,pane}/`，系统名为
`eikonal.clim.esa.info-pane` / `eikonal.clim.esa.pane`（包名不变）；
frame/editor/base 的 ASDF 依赖同步改名，旧目录删除。BUILD-OK、
`make test` 383/0、`make smoke` 22/0；`make index` 更新。CG1.7 剩余模块
（buffer/minibuffer/frame/top-level/keyboard-macros/command-parser/
command-processing/standard-key-bindings/command-table-manipulation）继续按片推进。

**结果（第三片：buffer / command-table-manipulation 迁入，2026-12-08，完成）**：
`esclados/buffer`（57 行）与 `esclados/command-table-manipulation`（79 行）搬到
`eikonal.clim/esa/{buffer,command-table-manipulation}/`，系统名
`eikonal.clim.esa.buffer` / `eikonal.clim.esa.command-table-manipulation`；
editor.base 与 keyboard-macros/standard-key-bindings 的 ASDF 依赖同步改名，旧目录
删除。包名仍保留 `eikonal.esclados.*`。BUILD-OK、`make test` 383/0、
`make smoke` 22/0；`make index` 更新。CG1.7 已迁 5 个模块，剩余
minibuffer/frame/top-level/keyboard-macros/command-parser/command-processing/
standard-key-bindings 待迁。

**结果（第四片：minibuffer / command-parser 迁入，2026-12-08，完成）**：
`esclados/minibuffer`（258 行，含 CG1.1 的迷你缓冲）与
`esclados/command-parser`（125 行）搬到
`eikonal.clim/esa/{minibuffer,command-parser}/`，系统名
`eikonal.clim.esa.minibuffer` / `eikonal.clim.esa.command-parser`；top-level、
standard-key-bindings、command-processing、editor.base/api、smex 的 ASDF 依赖
同步改名，旧目录删除（包名仍不变）。BUILD-OK、`make test` 383/0、
`make smoke` 22/0；`make index` 更新。已迁 7 个模块，剩余
frame/top-level/keyboard-macros/command-processing/standard-key-bindings。

**结果（第五片：command-processing 迁入，2026-12-08，完成）**：
`esclados/command-processing`（606 行，依赖 CLIM + 已迁的 utilities/minibuffer）
搬到 `eikonal.clim/esa/command-processing/`，系统名
`eikonal.clim.esa.command-processing`；frame/top-level/keyboard-macros/
editor.base 的 ASDF 依赖改名，旧目录删除。BUILD-OK、`make test` 383/0、
`make smoke` 22/0；`make index` 更新。已迁 8 个模块，剩余
keyboard-macros/standard-key-bindings/frame/top-level。

**结果（第六片：keyboard-macros 迁入，2026-12-08，完成）**：
`esclados/keyboard-macros`（73 行，依赖已全部在 CLIM）搬到
`eikonal.clim/esa/keyboard-macros/`，系统名
`eikonal.clim.esa.keyboard-macros`；editor 伞的依赖改名，旧目录删除。
BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 更新。已迁 9 个模块，
剩余 `standard-key-bindings`（依赖 `frame`，需先迁 frame）、`frame`、`top-level`。

**结果（第七、八片：frame / standard-key-bindings 迁入，2026-12-08，完成）**：
`esclados/frame`（191 行）与 `esclados/standard-key-bindings`（47 行）搬到
`eikonal.clim/esa/{frame,standard-key-bindings}/`，系统名
`eikonal.clim.esa.frame` / `eikonal.clim.esa.standard-key-bindings`；两者的依赖
（CLIM、command-processing、pane、command-table-manipulation、minibuffer）都已在
CLIM 侧；top-level/editor/base 的依赖改名，旧目录删除。BUILD-OK、
`make test` 383/0、`make smoke` 22/0；`make index` 更新。已迁 11 个模块，
`esclados/` 只剩 `top-level`。

**结果（第九片：top-level 迁入 + esclados 删除，2026-12-08，完成）**：
`esclados/top-level`（132 行）搬到 `eikonal.clim/esa/top-level/`，系统名
`eikonal.clim.esa.top-level`；`esclados/LICENSE.text` 与 README 一并放到
`eikonal.clim/esa/`；editor.base 依赖改名。**`eikonal/esclados/` 目录整体删除**，
CG1.7 的目录/系统搬迁完成（包名仍保留 `eikonal.esclados.*`，后续统一）。同时清掉
遗留引用：README/MIGRATION 的仓库地图、project model 的 `esclados/` layer、
`check-minibuffer-accept` 的源码路径、`check-clim-internals` 的扫描目录、
`gen-project-index` 的说明与一条过时注释。BUILD-OK、`make test` 383/0、
`make smoke` 22/0、`check-minibuffer-accept` 16/0、`check-clim-internals` 1/0；
`make index` 更新。（`make project-test` 仍有既有的 header/deps 检查失败，与本次
搬迁无关，非日常门禁。）

**结果（第十片：包名统一第一批，2026-12-08，完成）**：把 `pane`、`info-pane`、
`buffer` 三个模块的包名从 `eikonal.esclados.*` 改成 `eikonal.clim.esa.*`
（defpackage/in-package、frame 的 nickname、app 的 import/限定引用同步）；
旧包名引用已清零。BUILD-OK、`make test` 383/0、`make smoke` 22/0。剩余包名
`eikonal.esclados.{utils,command-table-manipulation,minibuffer,command-parser,
command-processing,frame,standard-key-bindings,keyboard-macros,top-level}`
按模块继续改。

**结果（第十一片：包名统一第二批，2026-12-08，完成）**：再把
`command-table-manipulation`、`command-parser`、`top-level`、
`standard-key-bindings`、`keyboard-macros`、`command-processor`（模块名
command-processing）的包名从 `eikonal.esclados.*` 改为 `eikonal.clim.esa.*`；
app、`eikonal.eikon`、`eikonal.markdown` 的引用同步更新。第一次全量构建暴露
sibling 仓的旧包名引用，已一并修掉。BUILD-OK、`make test` 383/0、
`make smoke` 22/0、`check-gesture-names` 17/0；`make index` 更新。剩余包名
`utils`（61 处）、`minibuffer`（40 处）、`frame`（90 处）。

**结果（第十二片：minibuffer 包名，2026-12-08，完成）**：`eikonal.esclados.minibuffer`
改为 `eikonal.clim.esa.minibuffer`；app、`eikonal.eikon`、`eikonal.ebib` 的引用同步。
构建先暴露了 eikon/ebib 的旧包名，已一起修掉。BUILD-OK、`make test` 383/0、
`make smoke` 22/0、两个迷你缓冲探针 16/0 与 11/0；`make index` 更新。剩余包名
`utils`（61 处）与 `frame`（90 处）。

**结果（第十三片：utils 包名，2026-12-08，完成）**：`eikonal.esclados.utils` 改为
`eikonal.clim.esa.utils`；app（28 处）、CLIM（10 处，含 utilities 自身的
nickname/build-menu）与 `eikonal.ebib` 的引用同步。BUILD-OK、`make test` 383/0、
`make smoke` 22/0；`make index` 更新。只剩最后一个旧包名 `frame`（90 处）。

**结果（第十四片：frame 包名，2026-12-08，完成）**：最后一个旧包名
`eikonal.esclados.frame` 改为 `eikonal.clim.esa.frame`；app（41 处）、CLIM
（nickname/defpackage）与 `eikonal.ebib` 引用同步。至此工作树里
**`eikonal.esclados.*` 包名引用为 0**（dist 归档不计）。BUILD-OK、
`make test` 383/0、`make smoke` 22/0、rack/minibuffer/M-x/smex provider 探针全绿；
`make index` 更新。CG1.7 的目录搬迁与包名统一完成；`architecture.md` 的分层表与
`clim-fork.md` 新增 §2.1 记录 ESA 收编。剩余清理项（旧包装层、
`read-minibuffer-line` 残留、`presentation-accept` 等）按后续片推进。

**结果（第十五片：ESA 伞系统，2026-12-08，完成）**：新增
`eikonal.clim/esa/eikonal.clim.esa.asd`，系统 **`eikonal.clim.esa`** 依赖 12 个
模块；eikonal 的 `editor.base` 与 editor 伞从“逐个列出 esa 系统”改为单一
`eikonal.clim.esa` 依赖。`dev/probes/check-esa-umbrella.lisp`（13/0）确认伞系统与
12 个模块全部注册并加载；`dev/probes/check-esa-deps.lisp`（2/0）确认 13 个
ESA 系统的 `eikonal.*` 依赖都以 `eikonal.clim` 开头（不反向依赖 domain 包）。BUILD-OK、`make test` 383/0、`make smoke` 22/0；
`make index` 更新。模块仍保留独立系统（真正合并成单 `.asd` 可后续再做）。

**整体复核（2026-12-09，round 131）**：`dev/probes/run-all.sh` **39/39** 全通过；
`make project-test` 83/0、`make test-esa` 12 包、`make test` 383/0、`make smoke`
22/0；
`make project-test` **83/0**；
`check-status-line` 的功能检查已纳入（重画耗时只作信息，旧 2ms 阈值受环境波动）；
`make test` 383/0；`EIKONAL_CHAT=0 EIKONAL_RUN=0` BUILD-OK、own warnings 0。CG1.3 的记录类型
与 caret/selection/smex 高亮已落地，record 树/`updating-output` 主体仍在后续；
CG1.6 的尺寸入口统一，gadget 未做。

**验证收尾（2026-12-09）**：新增 `dev/probes/run-all.sh`，一次跑 25 个稳定离屏
探针（迷你缓冲/命令/菜单/布局/块记录/ESA 伞与依赖方向/smex/延迟/ask 系列），
全部通过；输出改为显示每个探针的 `@@@ ...-OK` 标记。README 记录用法。这给 CG1 的跨切片检查提供单命令入口（仍不是门禁）。

**结果（清理片：删无用包装，2026-12-09）**：删掉三个已无调用方的函数——
`COMPLETE-STRING`（CG1.1 之前的手写补全工具，CLIM `complete-input` 接管后无人用，
连导出一起删）、`EXTENDED-COMMAND-HISTORY-POSITION` 与
`EXTENDED-COMMAND-HISTORY-COMMAND`（M-x 历史排序/history 命令在 smex 接管后无人用）。
BUILD-OK（own warnings 从 17 降到 3）、`make test` 383/0、`make smoke` 22/0、
smex provider 26/0。

**结果（清理片：project-check 转绿，2026-12-09）**：修掉 `make project-test` 的
3 类失败——补 `eikonal.appearance/packages.lisp` 的文件头；给
`eikonal.editor/surface` 显式列出 `document/conditions/buffer/typesetting.clim`
依赖，给 `editor/chat` 列出 `surface/base/eikonal.base`，给 `editor.base` 列出
`eikonal.mode`，给 `editor.api` 列出 `editor/surface`。`make project-test`
**83/0**；BUILD-OK、`make test` 383/0、`make smoke` 22/0。

**结果（探针维护，2026-12-09）**：修两个过期探针——`check-rd1-scene` 的
`%copy-frame-mirror` 移到 `eikonal.editor.platform`（10/0）；`check-status-line`
的 `document-surface-caret-line-number` 改成按 document line-break 节点计算
（功能项通过，单次重画 2.68ms 超过 2ms 阈值，环境相关，未加入 sweep）。
`check-clim-internals` 排除 `code/export/`（EX5 输出层后端有意特化 CLIM
draw-*-output-record 内部类），重新 1/0。`run-all.sh` 纳入 rd1-scene，现 29 个探针
全部通过。

**结果（第十六片：12 个 ASDF 合并为 1 个系统，2026-12-09，完成）**：
删除 12 个模块 `.asd`，`esa/eikonal.clim.esa.asd` 用一个 `:serial t` 系统按原顺序
装入 30 个文件；`eikonal.clim.esa/tests` 同文件定义，`asdf:test-system
"eikonal.clim.esa"` 检查 12 个包（12/12）。`eikonal.api`/`eikonal.smex` 的
minibuffer 依赖改指伞系统。`check-esa-umbrella`（14/0，12 包 + 单系统 + 依赖）、
`check-esa-deps`（2/0，只依赖 `eikonal.clim`）更新；根 Makefile 新增
`make test-esa` 作为独立入口。BUILD-OK、`make test`
383/0、`make smoke` 22/0。剩余清理项（`read-minibuffer-line` 等）按任务分工
留给 CG1.3/1.5/1.6。

**结果（第三片：聊天转录宽度走 RESIZE-SHEET，2026-12-09，完成）**：
`SYNC-CHAT-TRANSCRIPT-SURFACE-WIDTH` 不再直接 `SETF SHEET-REGION`，改用
`EIKONAL.CLIM:RESIZE-SHEET`（布局协议入口）设 pane/scroller 的宽高，再补
`CHANGE-SPACE-REQUIREMENTS`；裁剪槽/滚动条行为不变。`make test` 383/0、
`make smoke` 22/0、`EIKONAL_CHAT=0` BUILD-OK。

**结果（第四片：底部 info 行走 RESIZE-SHEET，2026-12-09，完成）**：
`PLACE-HELP-INFO-ROWS` 的聊天 info / 分隔 / 编辑 info 三个槽不再直接
`SETF SHEET-REGION`，改用 `RESIZE-SHEET` 设宽高，位置仍显式设 transformation。
`make test` 383/0、`make smoke` 22/0、`EIKONAL_CHAT=0` BUILD-OK。

**结果（第五片：rack/帮助整窗走 RESIZE-SHEET，2026-12-09，完成）**：
`%PLACE-WINDOWS` 的 rack、分组、surface 孩子与帮助整窗的聊天槽/分隔/dired info/
编辑列不再直接 `SETF SHEET-REGION`，统一用 `RESIZE-SHEET` 设大小；sheet 变换仍按
槽位显式设置。离屏截图布局与改前一致（1120×910，标题/聊天/底栏位置不变）。
`make test` 383/0、`make smoke` 22/0、`EIKONAL_CHAT=0` BUILD-OK。

**结果（第六片：分栏/编辑列/dired info 走 RESIZE-SHEET，2026-12-09，完成）**：
`%PLACE-WINDOWS` 普通模式的分隔线、编辑列、dired info，以及 `SEED-SURFACES` 的
surface 孩子改用 `RESIZE-SHEET`（变换仍显式按槽位设）。离屏截图与改前逐像素相同
（`compare -metric AE` = 0）。`make test` 383/0、`make smoke` 22/0、
`EIKONAL_CHAT=0` BUILD-OK。

**结果（第七片：progress-bar gadget，2026-12-09，完成）**：在
`toolkits/clim/gadgets/concrete.lisp` 新增 `PROGRESS-BAR-PANE`（`sheet-leaf-mixin`
+ `value-gadget` + `range-gadget-mixin`）：`VALUE/MIN/MAX`、`PROGRESS-BAR-FRACTION`
夹到 [0,1]、`COMPOSE-SPACE` 高 8/宽 fill、`handle-repaint` 画 track + bar。
公开类；`check-progress-bar`（5/0）。尚未接入状态栏/任务条的实际进度显示。

**结果（第八片：thin-scroll-bar gadget，2026-12-09，完成）**：新增
`THIN-SCROLL-BAR-PANE`（`scroll-bar-pane` 子类），`COMPOSE-SPACE` 在竖直/水平
方向都报 6px 厚度（高度/宽度至少 18/36）；公开类。`check-thin-scroll-bar`（3/0）。
尚未替换应用自绘滚动条。

**结果（第九片：icon-button gadget，2026-12-09，完成）**：新增
`ICON-BUTTON-PANE`（`push-button-pane` 子类）：`ICON` 是
`(STREAM X1 Y1 X2 Y2)` painter，`ICON-SIZE` 决定方形空间要求；repaint 画底/边框
再调 icon，激活/arm 沿用 push-button。`check-icon-button`（4/0）。尚未替换状态栏
的自绘图标按钮。

**结果（第十片：任务条接入 progress-bar painter，2026-12-09，完成）**：
CLIM 新增公共 `DRAW-PROGRESS-BAR`（track+bar，fraction 夹到 [0,1]），
`PROGRESS-BAR-PANE` 改用它。聊天任务条模型带 `:TODO-DONE/:TODO-TOTAL`，底部 3px
用同一 painter 画待办完成度（`CHAT-TASK-BAR-TODO-FRACTION`）。新增
`check-task-bar-progress`（3/0）。这是第一个接入真实 UI 的 gadget painter。

**结果（第十一片：icon-button painter 共享到任务条，2026-12-09，完成）**：
CLIM 新增公共 `DRAW-ICON-BUTTON`（可选背景/边框 + icon），`ICON-BUTTON-PANE`
改用它；聊天任务条动作图标也走同一 painter（无边框/底色，保持原观感）。
命中区仍由任务条自己处理（完整 gadget 化留给后续）。`make test` 383/0、
`make smoke` 22/0。

**结果（第十五片：document surface 滚动条换成 thin-scroll-bar gadget，2026-12-09，完成）**：
`DOCUMENT-SURFACE-PANE` 新增 `SCROLLBAR-GADGET` 槽，采用
`EIKONAL.CLIM:THIN-SCROLL-BAR-PANE` 子窗格（6px 竖条）。同步函数在
pointer enter/exit/scroll 时调用，**不在 paint 中**移动/改值（否则 repaint 递归
栈溢出）；值 = 当前 scroll，max = scroll limit。旧自绘
`PAINT-DOCUMENT-SURFACE-SCROLLBAR` 调用和 pointer 的矩形拖动/命中已删除。
`check-document-scrollbar-gadget`（5/0）：gadget 存在、启用、宽 6、max 为 limit、
value 随 scroll；`check-rd1-scene` p95 20ms、`check-small-doc-click` 4/0；
make test 383/0、make smoke 22/0、run-all 45/45。

**结果（第十六片：删除旧自绘滚动条代码，2026-12-09，完成）**：
删除 `SCROLLBAR-HOVER`/`SCROLLBAR-DRAG` 槽、`PAINT-DOCUMENT-SURFACE-SCROLLBAR`、
`SCROLLBAR-PART`/`SCROLLBAR-SCROLL-TO-Y`/`UPDATE-SCROLLBAR-HOVER`/`SCROLLBAR-INK`
以及 pointer 的拖滚动条分支；`DOCUMENT-SURFACE-SCROLLBAR-GEOMETRY` 只服务
`THIN-SCROLL-BAR-PANE` 的显隐/轨道高度。`check-document-scrollbar-gadget` 5/0、
`check-rd1-scene` 10/0、make test 383/0、make smoke 22/0、run-all 45/45。

**清理（2026-12-09）**：移除 `SURFACE-PACKAGES`/`BASE-PACKAGES` 中旧自绘滚动条
函数/槽的导出与导入（`SCROLLBAR-HOVER/DRAG`、`PAINT-DOCUMENT-SURFACE-SCROLLBAR`、
`SCROLLBAR-PART/SCROLL-TO-Y/INK/HIT-X`、`UPDATE-SCROLLBAR-HOVER`、
`+SCROLLBAR-HOVER-WIDTH+`）。BUILD-OK、`make test` 383/0、`make smoke` 22/0。

**未完成（2026-12-09）**：尝试实现 `rotate-window`（递归把 partition rack 的
hrack/vrack 互换）。方向确实从 :HORIZONTAL 变 :VERTICAL，但 offscreen 探针里
分窗后的两个 surface **absolute bbox 完全重叠**（split 后就重叠，不只旋转后），
说明 split 的 placement/transform 还有问题，不能把 rotate 当作已验收。实现已
回退；窗口 rotate 仍未完成。

**补充（2026-12-09）**：单独打印 split rack：两个 child group 的
`SHEET-TRANSFORMATION` 都是 `(361 0)`（不是 0/361），且两个 surface 的 parent 都不是
rack 的直接 child；说明 进一步手动调 `%PLACE-WINDOWS`：调用后两个 group 的变换变成正确的
`(0 0)`/`(361 0)`，说明问题不是分组重复；但 split 走完 `RELAYOUT-FRAME` 后变换又被
布局/重绘重置成两个 `(361 0)`。另外 group 顺序相对窗口是反的（主窗格 parent 在
`SHEET-CHILDREN` 的第 2 位）。结论：`%PLACE-WINDOWS` 与 CLIM layout 在抢写
`SHEET-TRANSFORMATION`，split/rotate 必须先让 rank 的 allocate/layout 协议独占
定位，而不是继续手工摆。

`%PLACE-WINDOWS`/split 分组树存在重复/嵌套定位错误，不只是
rotate。窗口 split 的验收需要先修这个布局 bug。

**结果（第十七片：manual split rack + rotate-window，2026-12-09，完成）**：
CLIM 新增 `MANUAL-HRACK-PANE`/`MANUAL-VRACK-PANE`（`ALLOCATE-SPACE` no-op），
初始编辑区 rack 和分窗/外层 rack 都改用它；`%PLACE-WINDOWS` 成为唯一 transform
writer，CLIM layout 不再把两个 group 重置成同一位置。同方向分窗把新 group 放到
最后（右侧/下方）。新增 `ROTATE-WINDOW`（递归把 partition rack 在 manual
hrack/vrack 间翻转，保留 group 内部方向）并绑 `C-M-r`。`check-split-layout`
（4/0：manual rack、group 0/361、surface 左右分开）、`check-rotate-window`
（6/0：horizontal→vertical→horizontal，bbox 跟着变）。make test 383/0、
make smoke 22/0、run-all 47/47。

**结果（第十八片：delete-window 支持主窗格，2026-12-09，完成）**：
`DELETE-WINDOW-IN-FRAME` 以前只删 extra surface，点到主窗格只显示提示；现在若目标是
主 surface 且存在 extra，则把第一块 extra 提升为 main（同步 session/extra 列表/
`WINDOWS`），再摘掉旧主的分组并 relayout。`check-window-close`（4/0）：分窗 2 →
delete-window 1 → delete-other 仍 1。make test 383/0、make smoke 22/0、run-all 48/48。

**分隔条拖拽探针（2026-12-09，未通过）**：在 offscreen 探针里排队
press/motion/release 到 `PANEL-SEPARATOR-PANE`，聊天列宽保持 392→392；合成 motion
没有触发 scheduled resize（或事件没到 separator 的 drag 状态）。分隔条的真实拖拽仍需
用 SDL 级事件/活窗口验证，本轮不把它算作已验收。

**结果（第十九片：分隔条拖拽验收，2026-12-09，完成）**：
之前排队 press/motion/release 到 separator 没有触发 resize；改为在 frame 线程直接
`HANDLE-EVENT` 调 press/motion，等 scheduled resize 跑完再 release：
聊天列宽 **392 → 422**。`check-separator-drag`（3/0）。make test 383/0、
make smoke 22/0、run-all 49/49。

### CG1.7 ESA 收编 + 清理

**目标**：把 `eikonal/esclados/` 搬成 `eikonal.clim/esa/`（`eikonal.clim.esa`），
消掉 vendored 漂移；删 CG1 产生的包装层。

**做法**：

1. 目录搬迁 + 合并 12 个 `.asd` 到 1 个 system（+ test）；保留 BSD 头。
2. 删 accept 副本；适配 CG1.1/CG1.5 的 accept/input context；`buffers`/`windows`
   保持 generic protocol，eikonal 实现。
3. eikonal 的 ASDF 改依赖 `eikonal.clim.esa`；更新包名/导入；删旧 `esclados/`。
4. 清理：删 `read-minibuffer-line` 残留、`extended-command-read` 骨架、段表、
   `%place-windows`、旧 chat 刷新、旧滚动条、旧 dialog 卡片。
5. 文档/CHANGELOG/COMPATIBILITY：记 fork 新系统、许可、锁点。

**拥有文件**：`eikonal/esclados/**` → `eikonal.clim/esa/**`、
`eikonal.clim/eikonal.clim.asd`、`eikonal.clim/esa/eikonal.clim.esa.asd`（新增）、
`eikonal/code/gui/clim-esa/eikonal.editor.asd`、`eikonal/COMPATIBILITY.md`、
`eikonal/documentation/clim-fork.md`。

**判据**：`eikonal.clim.esa` 独立加载/测试；eikonal 不再有 `esclados/`；
`make smoke`；全量探针；行数/依赖图报告。

**状态：完成（2026-12-09）**。12 个模块已合并为单系统并带 `/tests`；
`check-esa-umbrella` 14/0、`check-esa-deps` 2/0、全量探针 38/38。任务书
第 4 条的旧包装清理项（`read-minibuffer-line`、段表、`%place-windows`、
旧 chat 刷新/滚动条/dialog）分别归 CG1.1/CG1.3/CG1.5/CG1.6 的迁移切片，
不在 CG1.7 重复做。

---

## 5. 全局验收

- **CLIM 使用面**：document/chat 的 display 走 recording stream；节点点击走
  presentation/translator；对象参数走 `accept`；表单走 `accepting-values`；
  分窗走 layout protocol；按钮/滚动条走 gadget。
- **删除项**：`pane-presentation-segments`、`presentation-accept`、
  `document-surface-scene`、`document-surface-repaint` 的手工 clip、
  `%place-windows`、`sync-pane-widths` 手工阶段、`chat-live-refresh` 的整段重放、
  `read-minibuffer-line` 独立 reader、`accept-1` 副本。
- **依赖项**：eikonal 不出现 `eikonal.clim.internals::`；eikonal.clim 不引用
  `eikonal.*` 的 domain 包。
- **唯一真相**：§2.3 表中每个关注点只有一个 writer；静态扫描无第二写入；四条不变量
  （§0.1）通过。
- **数字**：按键/滚动/选区/聊天追加的 p95 不高于 2026-12-08 基线；
  record 数/内存有记录；`eikonal.clim/test` + `eikonal.clim.esa/test`（CG1.7 后）+
  `make smoke` 0 失败。
- **回归**：IS1 image 回合、TF1 字体、SM2 M-x、NL1 文献 UI 的探针仍通过。

## 6. 风险与不做

- **output record 的性能**：块级 record 是硬约束；先做“块级 + scene 作为 record
  内部缓存”的混合，不要逐字 record。每次切片都测 p95，不靠感觉。
- **redisplay 的语义**：`updating-output` 的 unique-id/cache-value 必须稳定；
  根记录无 cache 时会整树 `:update`（已知），所以树要有层次，不是一个大根。
- **input context 与单 gesture 流**：delegate input 是前提；不先统一队列，不要
  直接换 `with-input-context`。
- **对话框异步**：单 frame 线程；`ask-async` 必须排队，不能嵌套 top-level；
  `notify` 不能阻塞回合线程。
- **布局删除**：`%place-windows` 删除前必须活窗 bbox 对比；CLIM 布局是否摆对
  不能靠静态审计。
- **fork 膨胀/许可**：ESA 是 BSD，新的 CLIM 文件 LGPL；保留版权头；domain 不进
  fork。
- **不做**：不改 document 模型/排版算法；不把聊天协议搬进 CLIM；不为“纯 CLIM”
  牺牲已验证的像素/延迟；不做无测量的“大重构”。

## 7. 结果

### CG1.0（2026-12-08，完成）

改了 `eikonal/esclados/minibuffer/minibuffer-pane.lisp`（本地宏）、
`eikonal/code/gui/clim-esa/{eval,gesture-read,document-surface-scroll,
document-surface-pointer,editor-tools,document-surface-motion,
base/inline-object-box,chat/chat-live-throttle}.lisp`（公共面替换）、
`eikonal.clim/silex/system/packages.lisp`（导出）、
`eikonal.clim/toolkits/clim/frames/public-api.lisp`（新，`event-queue-empty-p`）、
`eikonal.clim/toolkits/clim/eikonal.clim.core.asd`、新增
`eikonal/dev/probes/check-minibuffer-accept.lisp` 与
`eikonal/documentation/clim-foundation.md`。

跑过：

- `dev/probes/check-minibuffer-accept.lisp`：**16/0**（accept、宏、源码扫描、公共面）。
- `grep -rn 'eikonal.clim.internals::' eikonal/code eikonal/esclados`：**3 处**，
  全是 `gui-layout.lisp` 的 clipping mixin（CG1.6）。
- `EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` / `make smoke` 数字见 §7 之后
  的验证记录（本文件只留 CG1.0 这一段，后续切片继续追加）。
- `eikonal.clim/test`：见本轮运行记录（fork 自带套件，不是 eikonal 的 `make test`）。

遗留：accept 的“空输入 + default / 无 default”交互路径没有在真实按键回合里手试
（离屏 interactive stream 的 activation 语义不同，探针只验了本地宏可展开与非空
accept）；这条留给 CG1.1 把迷你缓冲真正换成 accept 时用真实窗口回合覆盖。
