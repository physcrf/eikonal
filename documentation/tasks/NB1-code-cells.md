# NB1 可执行代码格（Jupyter / Org Babel 风格）

> 状态：`completed`（待效果确认）（2026-12-23 立案；2026-12-23 审查后修订；
> 2026-12-23 初版实现；2026-12-23 二次审查退回并完成 NB1.3 收口，见 §8）。
> 来源：作者 2026-12-23 问 `.eikon` 文档现在有没有代码执行框；确认指 Jupyter / Org
> Babel / TeXmacs 那种文档内可运行代码格，要求先把设计写下来。
> 范围：`.eikon` 文档内的可执行代码格：单元模型、`.eikon` 存取、显式运行、结果内嵌、
> Lisp 会话、命令与安全边界。首版只做 `.eikon` + Common Lisp + 文本结果。
> 不做：Jupyter kernel / `.ipynb` 兼容、多语言与沙箱、Markdown 代码格、打开即执行、
> 自动执行、富输出（图片/绘图/公式）与流式输出。
> 相关：[eikon-mode.md](../eikon-mode.md)、[document-model.md](../document-model.md)、
> [permissions.md](../permissions.md)、[eikonal.editor.asd](../../code/gui/clim-esa/eikonal.editor.asd)、
> [eval.lisp](../../code/gui/clim-esa/eval.lisp)、
> [eval-commands.lisp](../../code/gui/clim-esa/eval-commands.lisp)、
> [document-block-actions.lisp](../../code/gui/clim-esa/document-block-actions.lisp)、
> [document-structure-code.lisp](../../code/gui/clim-esa/document-structure-code.lisp)、
> [mode-document.lisp](../../code/mode/mode-document.lisp)、
> [eikonal-mode.lisp](../../code/eikon/eikonal-mode.lisp)、
> [eikonal-document.lisp](../../code/eikon/eikonal-document.lisp)、
> [page-codec.lisp](../../code/page/page-codec.lisp)、
> [page-nodes.lisp](../../code/page/page-nodes.lisp)、
> [document-session-tree.lisp](../../code/base/document-session-tree.lisp)、
> [document-session-edit.lisp](../../code/base/document-session-edit.lisp)、
> [platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp)、
> [word-boundary.lisp](../../code/gui/clim-esa/base/word-boundary.lisp)、
> [style-context.lisp](../../code/typesetting/clim/style-context.lisp)、
> [tree.lisp](../../code/markdown/tree.lisp)、
> [block-frames.lisp](../../code/typesetting/clim/block-frames.lisp)、
> [engine.lisp](../../code/typesetting/engine.lisp)。

## 0. 一句话

代码格是 `.eikon` 文档里显式声明的**复合块**：一个普通 `:code` 源码块加一组
`:code-output` 输出块。人按 `C-c C-c` 才运行，结果作为文档节点写回源码块下面；
打开、恢复、保存、导出和 agent 都不会运行它。首版只有 `.eikon`、Common Lisp 和
文本结果，复用现有代码卡、document 节点与 platform 求值设施。

## 1. 现状（2026-12-23）

### 1.1 文档里的代码块只是内容

- 代码块是 block-kind `:code`，语言在 `:language`，排版与 CLIM 画成带语言抬头的
  代码卡（[block-frames.lisp](../../code/typesetting/clim/block-frames.lisp)）。
  Markdown/聊天路径给代码文字 run 加 `:code` / `:code-block` 属性；`.eikon` 页面里的
  字符串只变成裸 text-run（[page-nodes.lisp](../../code/page/page-nodes.lisp)），
  eikon 插入块也只给 heading 补属性（[commands.lisp](../../code/eikon/commands.lisp)）。
  等宽、代码行高和语法着色在这些代码块上是否生效，NB1.1 先用探针确认或补齐。
  它没有执行状态、输出子节点、会话或“运行”语义。
- tree 后端的块内编辑支持同一个 run 内的替换和**扁平顶层块**的跨行编辑；嵌套块的
  跨行编辑明确留给后续（[document-session-tree.lisp](../../code/base/document-session-tree.lisp)）。
  因而 `.eikon` 代码格里的嵌套 `:code` 源码块目前按下 Enter、Backspace 合并行或跨 run
  删除时会报“跨 run 编辑只支持扁平的顶层块”。这是 NB1.1 的前置缺口。
- 文档侧动作只有复制代码块（`C-c C-b`）和设置/清除语言；两者都只认**顶层**代码块
  （[document-block-actions.lisp](../../code/gui/clim-esa/document-block-actions.lisp)、
  [document-structure-code.lisp](../../code/gui/clim-esa/document-structure-code.lisp)）。
  能力表里只有 `:block.code`（插入/编辑代码块），没有执行能力
  （[mode-document.lisp](../../code/mode/mode-document.lisp)）。
- `.eikon` 的块是通用页面元素：内存里是 `(:block :kind KIND :children … :attributes …)`，
  写盘是 `(block KIND (list children…) :attributes '…)`
  （[page-codec.lisp](../../code/page/page-codec.lisp)）。页面读取只执行已登记的页面
  操作符，代码块的正文是字符串数据，不会被求值；页面载入的白名单求值入口是
  `eval-page-form`（[page-whitelist.lisp](../../code/page/page-whitelist.lisp)）。
- Markdown 围栏代码解析成同一类 `:code` 块，info 串只保留语言
  （[tree.lisp](../../code/markdown/tree.lisp)）。Markdown 没有代码格或输出的表示。

### 1.2 已有的求值设施

- `eikonal.editor.platform` 已有 `eval-form` / `eval-string`
  （[eval.lisp](../../code/gui/clim-esa/eval.lisp)）：`:worker` 在**调用线程**里求值，
  不是后台线程；watchdog 超时用线程中断收尾。`:child` 走独立子进程（child image）；
  `:frame` 交给 frame 线程。结果总结成 eval-result，错误条件分类清楚。human 调用默认
  可进 debugger，agent 调用不进；`*read-eval*` 读入期关闭。
- `eval-form` 的 worker 路径默认 15 秒 watchdog，且不能传 NIL 关闭（内部
  `(or timeout 15)`）；执行包在 `call-with-image-write` 里，这个全局写锁默认等 5 秒，
  拿不到就返回 `image-busy`（[platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp)）。
  输出捕获把 `*standard-output*` 和 `*error-output*` 合进一个无上限字符串，不绑定
  `*trace-output*`（[eval.lisp](../../code/gui/clim-esa/eval.lisp)）。
- `eval-string` 只读一个 form；`eval-batch` 遇错仍会继续求值后续 form，并汇总所有
  form 的值（[eval.lisp](../../code/gui/clim-esa/eval.lisp)）。代码格需要的“先读完整
  格、读入错误整格不求值、运行错误停止、只显示最后形式的值”需要新的 runner 循环或
  扩展接口。
- `:worker` 求值会登记到 `*active-worker-evals*`；全局 `stop-all` 能中断它们
  （[eval-commands.lisp](../../code/gui/clim-esa/eval-commands.lisp)）。这是进程内
  中断，不回滚已经发生的半成品修改。
- 这是任意代码执行：`lisp-eval` worker 等同当前 OS 用户权限，没有符号黑名单或
  OS 沙箱；项目信任模型把页面正文与模型输出视为不可信内容，不可信内容不得自动
  触发工具（[permissions.md](../permissions.md)）。
- 后台工作把 UI 变更交回 frame 线程的既有入口是 `editor-call-on-frame`；document
  修改必须走 `session-edit` / document 事务，不能从工作线程直接改节点。
- `C-c C-c` 目前挂在全局命令表上，语义是聊天回合打断，不是文档命令
  （[chat-commands-presentation.lisp](../../code/gui/clim-esa/chat/chat-commands-presentation.lisp)）。

### 1.3 缺口

没有代码格节点/输出节点、会话、运行队列、状态、命令或键位；没有相关探针；
[tasks/README.md](README.md) 与 [roadmap.md](../roadmap.md) 之前都没有这一项。

2026-12-23 审查又确认四条前置缺口：

- tree 后端的嵌套块跨行编辑（见 §1.1）；
- page 层的代码格结构/重复 id 校验与缺失 id 归一化，让错误走 `page-form-error`
  只读占位路径；
- 非交互求值入口：无默认 watchdog、分离且有上限的输出捕获、取消句柄、按格总超时；
- 节点能力、粘贴（`:insert-nodes`）与 Markdown 写出的边界。

## 2. 目标与非目标

目标：

- `.eikon` 里可以声明代码格，源码仍可当普通代码块编辑（含 Enter/Backspace 跨行、
  删除和粘贴）、着色、复制、改语言；输出以文档节点存放在格下。
- 只有显式用户命令才运行；运行当前格、运行全部（先确认）、中断、清除输出。
- 首版支持 Common Lisp：格内多个顶层形式按顺序求值，捕获输出文本，显示错误与最后
  形式的值；同文档的格在共享宿主 image 里求值（同名会话共享当前包），`in-package`
  影响该会话后续格。
- 运行不阻塞 frame 线程；完成后的输出替换是一个文档事务；被删除/关闭的格不把结果
  写进别的文档。
- 打开、恢复、保存、导出、Markdown 围栏、agent 调用都不执行格内代码；只读文档不能
  运行。
- 输出是普通 document 节点，排版/导出复用现有链路；代码格的光标、选区、表格与
  单元格等既有行为不回退。

非目标：

- 不做 Jupyter 协议、`.ipynb` 读写、内核管理、远程执行、自定义语言插件市场。
- 首版不做多语言、子进程/沙箱后端、虚拟环境、包依赖自动安装。
- 首版不做 Markdown 代码格，不改 Markdown 围栏的语义。
- 不做打开即运行、保存时运行、agent 自动运行或“伪运行”（用注释假装执行）。
- 不做富输出（图片/绘图/公式/表格）、流式 stdout、图形化运行按钮、源码哈希过期
  标记、单格 `:results none` 持久化开关；这些留作后续确认。
- 不引入新的文档核心节点类型；Document 仍只认识通用 block + 文本/行内对象。

## 3. 设计

### 3.1 单元形状与文档模型

代码格是新的 block-kind `:code-cell`，第一个子块是普通 `:code` 源码块，其后是零个
或多个 `:code-output` 块：

```lisp
(block :code-cell
  (list
    (block :code (list "(+ 1 2)") :attributes (:language "lisp"))
    (block :code-output (list "3") :attributes (:stream :result)))
  :attributes (:id "c-7f3a91" :session "main"))
```

首版代码格只允许出现在文档顶层；`:code-cell` 不得嵌套在别的块里，`:code-output` 只能
作为代码格的子块。

- **源码**仍是 `:code` 块：语言、文本 children、语言抬头、光标/编辑/选区、代码复制
  和语法着色全部沿用。`code-cell` 只有一个源码块；没有源码块的格非法。
- **输出**是 `:code-output` 块，children 是普通节点。首版只写文本 run + 行换行；
  输出块的 `:stream` 取 `:stdout` / `:stderr` / `:trace` / `:result` / `:error`。输出块是
  **普通文档内容**，用户可以看到、选中、复制、编辑；下一次运行会整组替换。
- **身份**是格属性 `:id`（字符串）。在创建格、读入补全和校验归一化时生成；编辑
  源码不改变它；同一文档内唯一；读入缺失时由页面归一化补一个，写盘总是写出。运行
  开始不补 id：运行入口发现缺 id 或重复 id 直接报可读错误，不修改 document。它
  只用于运行归属和以后的过期判断，不是内容哈希。整格复制/粘贴（如拷贝节点）生成新
  id；同一文档内移动保留 id。
- **会话**是格属性 `:session`（字符串，缺省 `"default"`）。会话运行态不写盘；保存的
  只有名字。会话状态随文档关闭而丢弃。
- **可选超时**是格属性 `:timeout`（正整数秒，缺省无自动超时）。保存和读入保留；非法值
  按页面错误处理。
- **普通 `:code` 块不变**：只有当块是 `:code-cell` 的子块时才可执行；文档里已有的
  普通代码块不会因为加了这个系统而变成可运行单元。
- 结构校验：首版代码格只允许在文档顶层；`:code-cell` 的第一个子块必须是 `:code`，
  后续只允许 `:code-output`；`:code-output` 只允许作为 `:code-cell` 的子块。违反
  结构或 `:id` 重复按页面错误处理：校验必须发生在 **page 层**（在 `document`/`block`
  页面操作符调用链里执行注册的校验钩子，或在求值 document 前由 page 钩子归一化/
  校验），这样错误会被 `eval-page-form` 捕获成 placeholder，得到整页只读、显示
  源码占位。不能在 `eikonal-document-from-page` 或 document 构造后再抛错——那会走
  打不开页面的错误/源码回退，不是只读占位。校验逻辑和页面钩子必须能被 page 层使用
  （见 NB1.1 做法），不能只放在 `eikonal.eikon` 里。不静默修复。
- 编辑不变量：在代码格子块边界输入文字/换行、删除源码子块等操作不能产生非法结构。
  编辑器应把源码/输出内的正常编辑路由到正确的子块；会在代码格层插入 sibling 文本、
  删除源码块等操作必须在提交前被拒绝并给消息，或由 document 边界校验拒绝，不能等
  载入时兜底。
- 选择**复合块**而不是给普通 `:code` 加 `:executable` 属性：源码/输出必须一起被
  复制、删除、运行和写盘；输出是正文内容不是属性值；把输出放进属性会让排版、
  光标、导出和替换都绕过 document 节点。复合块与现有 `:figure` + `:caption`
  的组合先例一致。

### 3.2 `.eikon` 存取与 Markdown 边界

- `.eikon` 页面把代码格写成普通 `(block :code-cell …)`（见 §3.1）。源码是字符串，
  载入时只作为字符串数据读入，**不按 Lisp 求值**；输出块里的对象走现有页面对象
  （例如以后的图片）与
  `:requires` 推导，但首版只有文本，不需要额外 provider。
- 写盘保留源码、`:language`、`:id`、`:session`、可选 `:timeout` 和 `:code-output`
  子块；运行状态、队列状态、当前包、线程句柄都不在文档里，也不写盘。保存后重新
  打开得到静态输出；不会重算。
- Markdown 围栏仍解析为普通 `:code` 块，保持不可执行。任何把含 `:code-cell` 的
  document 写到 Markdown 的路径都必须**显式拒绝或报诊断**，不能静默丢掉源码/
  输出：Markdown canonical writer 在无法从节点重建时会退回块的 `:raw`
  （[tree.lisp](../../code/markdown/tree.lisp)），所以必须在写出入口显式识别
  `:code-cell` / `:code-output` 并报诊断，不能依赖未知块 fallback。粘贴/插入也不能
  把代码格带进 Markdown 文档（见 §3.6）。后续若要做 Markdown 代码格，另立任务
  定义围栏与结果交界语法。
- 导出（SVG/PDF）把输出当普通节点处理；首版不增加代码格外框，因此不需要新的导出
  分支。若以后加格壳/运行按钮，必须同时覆盖排版、SVG 与 PDF，不能只在 GUI 画。

### 3.3 会话与执行后端

- 语言执行器用一张注册表：`language`（大小写不敏感字符串）→ runner。首版注册
  `"lisp"` / `"common-lisp"`；没有执行器的语言报可读错误，不偷偷用 Lisp。
- runner 接口实际接收（关键字参数）：源码字符串、会话、格超时、三路有界输出流
  （`:stdout` / `:stderr` / `:trace`）和 `:package-updated` 回调；返回
  `(:status :condition :printed :package)`，状态为 `:ok` / `:failed` /
  `:cancelled` / `:timeout`。editor 侧把流与最后形式的值转成 `:code-output` 节点。
  runner 不依赖 document 类型，便于以后接子进程或别的前端；首版没有独立的取消
  对象，取消由调度器中断已登记的 worker 线程完成。
- 首版 Lisp runner 在**文档级 worker 线程**里执行，不能在命令/frame 线程调用
  `eval-form` 的 `:worker` 路径——`:worker` 只是当前线程加 watchdog。它使用
  NB1.0 准备的**非交互求值入口**（`eval-form-noninteractive`），不依赖
  `eval-form`/`eval-string`/`eval-batch` 的默认行为。这个入口和行为至少要接受：
  - 非交互 caller/参数：不进 debugger，失败直接成为输出块；不能靠伪装成 agent 关
    debugger。
  - 无默认 watchdog；可传入总时长（按格剩余时间跨 form 计算）。
  - `*standard-output*` / `*error-output*` / `*trace-output*` 分离且有上限的内存流
    （上限在捕获流上生效，不能等 watchdog 超时前无界增长）；代码自己起线程打印的
    内容不保证捕获。
  - 取消通过调度器线程中断和 worker 登记完成，供 `code-cell-interrupt` 与全局
    `stop-all` 使用。
  - 取最后形式的值、当前包和 form 级结果；现有 `eval-batch` 遇错不停止且汇总所有值，
    不能直接复用。
- 执行细节：
  - 先把整格读完再求值（`*read-eval*` 关闭）；读入错误或只读到半个形式时整格不求值，
    只显示错误输出。整格预读意味着同一格前面的 `(in-package ...)` 不会改变本格后续
    form 的读取；会话的包切换只影响该会话后续格。这是本版的有意语义，探针要覆盖。
  - 多个顶层形式按顺序求值，遇到错误停止后续形式；打印输出从各形式捕获，最后形式的
    值（多值逐个）显示为 `:result`。**不做**流式输出，运行期间只显示运行状态。
  - 会话保存当前包；缺省包为 `CL-USER`。同一 image 里定义本身仍是全局可见的，不
    承诺会话间隔离。
  - 这是任意代码执行，不是沙箱；与 `lisp-eval` 同一信任级别。首版不接受
    `:child`/隔离保证，也不给“安全执行不可信代码”的承诺。
- 输出文本有每格上限（缺省约 256 KiB，可配置），超过时截断并写明确标记；值打印
  也受 print limits / 长度限制，避免巨大结构冻结界面。

### 3.4 队列、生命周期与取消

- 每个文档一条 FIFO 执行队列，同一文档一次只有一个格在运行。`run-all` 按文档顺序
  拍下格列表后入队，跨会话也串行，保证可解释。注意宿主 image 的写锁是全局的
  （[platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp)）：**首版求值
  实际全局串行**，各文档可以各自排队但同一时刻只有一个代码格在求值；不能把
  `image-busy` 当作单元格的失败。实现要么在 runner 层加全局执行调度，要么在取得
  执行权后才进求值入口；不承诺不同文档并行求值。
- 入队时拍源码快照（格 id + 源码 + 会话 + 语言）；排队期间编辑源码不改变已排队
  任务的输入，但结果仍按 id 落到当前格。运行结果回来时格已删除、文档已关闭或
  已换文档，就丢弃，不找“看起来像”的格。
- 完成输出替换是对该格孩子的一次文档事务：保留源码块，删除旧输出块，插入新输出
  块；失败也留下 `:stream :error` 的输出块。它是可撤销的文档修改，并让文档变脏。
- 关闭文档取消排队；运行中的格尽力中断，结果丢弃。`code-cell-interrupt` 只取消
  当前文档当前运行；现有全局 `stop-all` 仍应能中断正在跑的格（复用 worker 登记），
  但不要让全局 Stop 的语义变成“清除所有输出”。
- 超时：缺省不设自动超时（长计算是 notebook 的正常用法），可给格加可选
  `:timeout` 秒数；它是该格的总执行预算（跨全部 form 计时，不是每个 form 一次），
  经取消句柄发出中断。中断命令可靠发出取消；超时/中断都是进程内中断，不回滚已
  发生的修改，失败原因写入错误输出。
- 只读会话/只读页面拒绝运行；能力不允许时同样拒绝。运行不检查或修改 Markdown
  围栏，也不在载入/恢复/导出时触发。

### 3.5 异步、文档事务与重画

- 运行线程不是 frame 线程；它只求值并收集输出，绝不直接改 document 或 view。
  完成/进度更新通过现有 frame 交接机制回到 frame 线程，再走 `session-edit` /
  document 事务。
- 运行态（`queued` / `running` / `done` / `error` / `cancelled`）是文档侧的瞬态表，
  key 用格 id，不进 document 节点、不写盘、不拿它当内容做撤销。界面至少要在模式行/
  消息与输出块上能看到状态；格头的 chips 若以后加，只从瞬态表画。
- 输出替换只使该文档的版面失效一次并按现有 surface 重画路径刷新，不重排无关窗格、
  不整篇重投影聊天/转录。运行开始时不得写 document，避免每按一次键就标脏。
- 撤销：输出替换按 document 事务记录；撤销后输出回到旧值，但会话求值产生的副作用
  不会回滚（与现有 eval 的事实一致，要在文档里写明）。

### 3.6 命令、键与能力

新增文档操作和能力：

- 插入操作 `:insert-code-cell`（需要 `:block.code`）创建顶层 `:code-cell` 源码壳：
  新建 `:code` 子块、默认 `:language "lisp"`、`:session "default"`、新 `:id`。
  它登记到操作→能力表；现有 `session-edit` 的操作白名单只有 `:insert-block`/
  `:insert-nodes` 等（[document-session-edit.lisp](../../code/base/document-session-edit.lisp)），
  要么扩展白名单，要么走 `:insert-block` 并在命令层单独检查新能力。
- `:code-cell` / `:code-output` 节点能力映射为 `:code.execute`（而不是通用
  `:block.edit`）；执行操作 `:execute-code-cell` 同样需要新能力 `:code.execute`
  （登记到 `+document-capability-keywords+` 与操作→能力表）。`eikon-mode` 声明它；
  Markdown 模式和只读模式在 NB1 不声明。命令在执行前问能力，不能靠“命令表里没绑键”
  充当安全边界。
- 粘贴/整节点插入走 `:insert-nodes`；当前它只检查可编辑性、跳过逐节点能力检查
  （[document-session-edit.lisp](../../code/base/document-session-edit.lisp)），
  而复制粘贴（[document-yank.lisp](../../code/gui/clim-esa/document-yank.lisp)）就走
  这条路径。
  NB1 必须补上代码格/输出的节点能力检查，或者在 Markdown 写出入口显式拒绝，不能让
  复制的代码格绕过 mode 边界。

命令（放 document-editor 命令表，避免影响聊天输入框）：

- `code-cell-run`（`C-c C-c`）：运行光标所在格的源码；光标在格内源码或输出上都
  归到该格。不在格内给消息、不执行。绑定在 `document-editor` 表，chat-input-table
  仍继承 global 的聊天打断，二者不互相覆盖。只读页面没有 `document-editor` 表，
  `C-c C-c` 会回落到 global 的聊天打断；运行命令只在 `document-editor` 表并通过能力
  检查，只读状态下不可用/被拒绝。验收直接调用能力层或命令入口，不依赖绑定键。
- `code-cell-run-all`：先确认（多于一个格时），再按文档顺序入队；首版只扫描顶层
  代码格（与只允许顶层格一致）。
- `code-cell-interrupt`、`code-cell-clear-output`、`insert-code-cell`：首版走 M-x；
  键位先不与 eikonal 现有 `C-c` 前缀冲突，后续再定。
- 现有代码复制/改语言命令要认识代码格里的嵌套源码块；普通顶层代码块的行为不变。
  “只认顶层代码块”的现有假设在实现时改成“找到最近的源码块/格”，不能只改一处分叉；
  词边界判定也只读顶层节点（[word-boundary.lisp](../../code/gui/clim-esa/base/word-boundary.lisp)），
  代码格源码要按 `:code` 计算词边界，需要同一套祖先查找。

### 3.7 呈现与导出

- 源码沿用代码卡与语言抬头，不另造代码渲染器；输出块在源码卡下面按其块种类排版。
  首版不加代码格外框/运行按钮，避免新增排版分支与 SVG/PDF 分支。
- 错误输出不得转成 document 的 placeholder，也不新增块框/标头。`:stream :error`
  不能只放在输出块属性上：现有样式上下文从 text-run 属性读取 `:face` / `:ink`
  （[style-context.lisp](../../code/typesetting/clim/style-context.lisp)），要么在
  生成输出 run 时写对应的 `:face`/`:ink`，要么在 style context 增加 block/stream
  映射。
- 构造源码 run 时要确保 `:code` / `:code-block` 属性存在（载入、插入、运行后重建
  都一样），否则等宽字体、代码行高和着色不会按代码文本呈现；NB1.1 用探针确认当前
  `.eikon` 代码块的行为并补齐。
- 输出块占普通文档位置，光标可以进入；用户编辑输出不会触发任何运行，下一次运行
  替换整组。需要代码格整体复制/移动时，复制的是块节点和它的全部输出。
- 运行状态只画在 view/瞬态层；不改输出块的属性来表达 running。

### 3.8 安全与权限

- **只有显式用户命令**触发求值。页面打开/自动保存恢复/文档重新载入时，`:code-cell`
  的源码只是字符串；白名单页面求值路径不变。必须加探针证明载入含 `(error …)` 或
  置全局标志的格不会执行。
- 代码格不是“可信页面内容自动执行”的例外。不可信文档的格同样 inert；用户显式
  运行等同于用户主动执行一段代码，信任模型与 `lisp-eval` 相同，不是沙箱。
- 首版运行命令 `:agent-callable :no`；agent 仍可用自己的 `lisp-eval`（按现有
  权限/审批），但不能通过文档里的格绕过动作空间。以后要允许 agent 触发，必须另行
  过 pre-execute/审批/动作空间，并把结果写回文档的副作用纳入审计。
- 输出是文档内容，不是可执行代码；渲染输出、链接点击、图片解码走现有内容路径，
  不因“它来自输出”自动触发工具或执行。
- 关闭/删除文档不承诺回滚 Lisp 镜像里的定义与副作用；这一条要写进面向用户的
  文档，而不是只在任务页里。

## 4. 切片与验收（默认一次一个）

### NB1.0 基础设施前置（2026-12-23 审查新增）

**做法**：

- tree 后端支持嵌套块跨行编辑：同 run 外、带祖先路径的插入/删除/替换要能重建整条
  祖先链（Enter、Backspace 合并行、C-k、粘贴带换行、跨 run 删除）；不能只支持
  顶层块（[document-session-tree.lisp](../../code/base/document-session-tree.lisp)）。
- page 层增加代码格校验/归一化钩子：结构、顶层限制、`:id` 唯一、缺失 `:id` 补全，
  在 `eval-page-form` 能捕获的路径里抛 `page-form-error`，得到整页只读占位；document
  构造/编辑边界也拒绝会产生非法代码格的操作。
- 新增非交互求值入口（或明确扩展参数）：不进 debugger、无默认 watchdog、分离且有
  上限的 stdout/stderr/trace 捕获、取消句柄、按格总超时、取最后形式的值和包；
  不改变现有 human/agent eval 的默认行为（[eval.lisp](../../code/gui/clim-esa/eval.lisp)）。
- 明确并实施能力/粘贴边界：`:code-cell`/`:code-output` 节点能力映射、`:insert-nodes`
  的逐节点检查、Markdown 写出显式拒绝。

**验收**：

- 新增探针分别覆盖嵌套跨行编辑、页面校验只读占位/缺 id 归一化、非交互求值语义
  （超时/取消/输出截断/包/错误停止）、粘贴与 Markdown 拒绝；现有 `make test` 与
  `make doc-refs` 通过。
- 这些前置项没有完成前，NB1.1/NB1.2 不开工。

### NB1.1 单元模型与 `.eikon` 存取（低风险，先做）

**做法**：引入代码格/输出块的纯 CL 模型（建议独立内容系统，只依赖
`eikonal.document`，不把新类型塞进 document 核心；页面校验钩子必须能被
`eikonal.page` 调用或注册，不能落入“只能放 `eikonal.eikon`、页面求值阶段用不上”的
ASDF 方向死角）。加构造器/访问器/结构校验与缺失 id 归一化、id 生成、复制粘贴
re-id、`:id`/`:session`/`:timeout` 属性读写、顶层限制与编辑不变量、`.eikon` 页面
roundtrip 与 Markdown 写出显式拒绝；加 `insert-code-cell` 命令（默认语言/会话/新
id）与 `:block.code` 能力映射；让现有代码复制/改语言命令和词边界判定识别嵌套源码
块；确认或补齐源码 run 的 `:code`/`:code-block` 属性与错误输出 face。

**验收**：

- `.eikon` 写读往返保留源码、语言、id、session、可选 timeout、输出块与文本；
  普通 `:code` 块不受影响；非法格结构/重复 id/非顶层代码格报页面错误且整页只读
  占位；缺失 id 在页面读取时补全且有稳定结果；`:requires` 只从真实页面对象推导。
- 载入一个代码内容包含 `(error "should not run")` 的页面，页面能正常显示，但错误
  不触发、不会产生输出（在新探针里放一个会改变全局标志的形式验证）。
- Markdown 围栏仍是不可执行的 `:code`；含代码格的文档写 Markdown 明确失败，不丢
  源码/输出（包括块带 `:raw` 的情况）；把代码格粘贴/插入 Markdown 文档的路径
  也被拒绝。
- 代码卡、语言抬头、光标移动（含词边界）、选区、复制和改语言对嵌套源码块工作；
  Enter、Backspace 合并行、C-k/跨 run 删除和带换行粘贴也工作；普通顶层代码块的
  原有探针仍通过。
- 整格复制/粘贴得到新 id，整格移动保留 id；删除块内源码子块、在代码格父子块边界
  插入文本等操作被明确拒绝或路由到正确子块，不会产生非法结构。
- 源码 run 的等宽/代码行高/着色和错误输出 face 有探针覆盖（§3.7）。

### NB1.2 Lisp 执行与结果（核心）

**做法**：在 platform 求值设施旁做代码格运行服务（语言注册表、文档级 FIFO、
会话、线程/取消、输出收集、frame 交接）和 Lisp runner；使用 NB1.0 的非交互求值
入口，runner 自己起线程；首版求值受全局 image 写锁约束、按全局串行处理，不把
`IMAGE_BUSY` 暴露成单元格失败。加 `code-cell-run` / `code-cell-run-all` /
`code-cell-interrupt` / `code-cell-clear-output` 命令与 `:code.execute` 能力；
输出替换走 document 事务；加运行态瞬态表和可读的错误/超时/截断结果。

**验收**：

- 一个 Lisp 格：`(+ 1 2)` 运行后输出结果为 `3`；多个形式只显示最后形式的值，
  print 文本被捕获；读入错误时整格不求值；运行时错误成为 `:error` 输出且后续形式
  不跑；`in-package` 改后续格的包；同一格前面的 `in-package` 不改变本格后续 form
  的读取（有探针）；两个格共享定义；`run-all` 只按顶层格顺序跑，运行中被编辑/
  删除/关闭的格不串到别处；只读页面拒绝运行。
- stdout / stderr / trace 分别捕获并显示；单格输出 256 KiB 上限在捕获流上生效，
  超限有明确标记；值打印受 print limits。没有默认 15 秒 watchdog：超过 15 秒且未设
  `:timeout` 的格能正常完成；`:timeout` 按格总预算生效；中断/超时产生明确输出。
- frame 线程在 `(sleep 5)` 的格运行期间仍响应输入/滚动；C-c C-c 在文档里运行当前
  格、在聊天输入框里仍打断聊天回合；不入 debugger；超时/中断有明确输出；全局
  Stop 能停当前格。
- 两个文档同时排队时按全局串行执行，不出现 `IMAGE_BUSY` 作为单元格失败，关闭一个
  文档不破坏另一个文档的队列；关闭文档取消排队、运行中的结果丢弃。
- 输出替换是一次事务、可撤销、让文档变脏；没有输出时不留空输出块；运行开始不写
  document、不标脏；运行结果按格 id 落到当前格，格已删除/换文档时丢弃。
- 新探针通过：建议 `code/eikon/tests/check-code-cell.lisp`（模型/codec）与
  `dev/probes/check-code-cell-exec.lisp`（求值/队列/取消/输出/超时），再加离屏
  frame 探针覆盖键位、文档事务与重画；`make test` / `make doc-refs` 通过。GUI
  要有离屏 frame 或真实窗口证据。

### NB1.3 审查回归收口（2026-12-23 二次审查新增）

**做法**：

- 修好代码格源码的编辑属性：新建空格的首次键入、Enter 后新行键入、带换行粘贴、
  Backspace 合并行等路径，新生成或重建的 text-run 必须继承 `:code` /
  `:code-block`；不能只在页面读取、构造器和手工测试节点时补属性。实现应从所在
  `:code` 块统一继承，不在每个命令里各补一份。
- 页面/节点校验补 `:code-output :stream` 白名单
  （`:stdout` / `:stderr` / `:trace` / `:result` / `:error`），或在任务中明确它
  不是结构错误；不得让未知 stream 静默载入。
- 把运行态接到界面：至少让 `:queued` / `:running` 在模式行、消息或格状态上可见；
  `code-cell-run-status` 不能只给探针用。按现有 frame 交接与重绘路径实现。
- 对齐实际 runner 接口与 §3.3 的“输出回调 + 取消句柄”描述：要么补取消句柄/
  结构化输出所需接口，要么改任务文；NB2.1 会依赖这个契约。
- 明确普通 `.eikon` `:code` 块是否也补 `:code` / `:code-block`（§1.1）。若只在
  代码格范围内承诺，修改 §1.1 的措辞；若普通代码块也修，则纳入本切片。

**验收**：

- 新增属性回归探针：insert-code-cell 后直接键入首字符、Enter 后在新行键入、
  多行粘贴、Backspace 合并行，源码 text-run 均保留 `:code` / `:code-block`；
  回归后模型 39、求值 49（其中 7 项是后来 NB2.1 的结构化结果用例）、离屏
  frame 23 项全部通过。
- 未知 `:stream` 页面（若定为非法）打开为只读占位且整页源码可见；节点编辑同样
  拒绝。
- 补上 §4 已有但未覆盖的探针：只读页面拒绝运行、多于一个格的 `run-all` 确认与
  顺序、关闭一份文档不影响另一文档队列、错误输出 `:face :error`、运行态界面可见。
- `make test` / `make doc-refs` 通过；GUI 变化有离屏 frame 证据。

### 未承诺后续

Markdown 代码格、更多语言/子进程后端、富输出（图片/绘图/公式/表格与 display
协议）、流式 stdout、格头运行按钮/状态 chip、单格 `:results none`、源码哈希过期
标记、Jupyter/`.ipynb` 导入导出。只有 NB1.0 → NB1.1/NB1.2 完成后确认方向，才
另立任务；不在这几个切片里顺手加。2026-12-24 的 NB3 已另立任务实现格头运行按钮、
状态 chip 与卡片现代化；本清单其余项仍保留。

## 5. 待确认（默认推荐）

1. 代码格用新的 `:code-cell` 复合块（源码 `:code` 子块 + `:code-output` 子块），
   不给普通 `:code` 加可执行属性；首版代码格只允许顶层。（推荐）
2. `:id` / `:session` / 可选 `:timeout` 写进 `.eikon`，输出默认随文档保存；运行态
   不保存；id 在创建/读入/归一化生成，复制生成新 id、移动保留，运行开始不改
   document。（推荐）
3. 首版只做 `.eikon` + Lisp + 文本输出；Markdown、其他语言、富输出后续。（推荐）
4. Lisp 在宿主 image 的独立 runner 线程里执行（与 `lisp-eval` 同信任级别，不承诺
   沙箱），使用 NB1.0 的非交互求值入口，缺省无自动超时、可中断；首版求值全局串行，
   `run-all` 先确认。（推荐）
5. `C-c C-c` 只在 document-editor 表运行当前格；`run-all`/中断/清空/插入先走
   M-x，不与现有 `C-c` 键冲突。运行命令首版不对 agent 开放。（推荐）

## 6. 记录

- 2026-12-23：立案（`design`，未开工）。只新增本任务页并在
  [tasks/README.md](README.md) 当前队列登记；未改生产代码、未开运行探针。现状按
  当日代码摸查：代码块只有内容与复制/语言命令；`.eikon` 载入不执行代码；platform
  已有 worker eval、watchdog、全局取消与 frame 交接；`C-c C-c` 当前是全局聊天打断。
  等作者确认 §5 的默认推荐后开工 NB1.1。
- 2026-12-23：审查后修订。新增 NB1.0 基础设施前置（tree 嵌套块跨行编辑、page 层
  校验/归一化、非交互求值入口、能力/粘贴/Markdown 边界）；修正现状里
  `:code`/`:code-block` 属性、`:worker` 线程语义、默认 watchdog、全局 image 写锁、
  输出捕获与 `eval-batch` 的描述；补上 `:id`/复制粘贴/运行开始不改文档、只允许
  顶层、`:timeout` 总预算、错误输出 face、词边界和源码 run 属性等边界。未改生产
  代码；`make doc-refs` 通过。开工顺序改为 NB1.0 → NB1.1 → NB1.2。
- 2026-12-23：二次审查。复跑 31+36+22 项探针与 `make doc-refs` 通过；新增审查探针
  发现源码插入丢代码属性、`:stream` 未校验等，见 §8。状态由 `completed` 退回
  `in-progress`，新增 NB1.3。
- 2026-12-23：NB1.3 收口。修复源码插入/跨行编辑/普通 `.eikon` 代码块的代码属性，
  补 `:stream` 校验、运行态消息、run-all 确认拆分与回归探针；`make test` / `make
  test-fast` / `make doc-refs` 通过，状态回到 `completed`（待效果确认）。

## 7. 实现记录（2026-12-23）

**状态**：`completed`（2026-12-23 二次审查修复后，待效果确认；初版记录与 NB1.3
收口见 §8）。

**完成范围**：

- NB1.0：tree 嵌套块跨行编辑、page 层代码格校验/缺 id 归一化、document 块编辑
  边界校验、非交互求值入口、能力/粘贴/Markdown 边界。
- NB1.1：独立内容系统 `eikonal.code-cell`（模型、runner 注册表、page 归一化与
  document 校验）、`.eikon` roundtrip、顶层限制、复制 re-id/重复 id 拒绝、
  `:timeout` 属性、嵌套源码块的复制/改语言/词边界。
- NB1.2：文档级 FIFO 队列、Lisp runner、分离且有上限的 stdout/stderr/trace 捕获、
  无默认 watchdog、可选按格总超时、取消/文档脱离、frame 交接与输出事务、命令
  `code-cell-run`（`C-c C-c`）/`code-cell-run-all`/`code-cell-interrupt`/
  `code-cell-clear-output`/`insert-code-cell`。

**主要改动**：

- 新系统：[eikonal.code-cell.asd](../../code/code-cell/eikonal.code-cell.asd)、
  [code-cell.lisp](../../code/code-cell/code-cell.lisp)、
  [packages.lisp](../../code/code-cell/packages.lisp)。页面读取把代码格源码字符串
  规范成带 `:code`/`:code-block` 的 text-run；缺 id 补成 `code-cell-N`。
- 文档与页面：[document-session-tree.lisp](../../code/base/document-session-tree.lisp)
  （嵌套块跨行编辑）、[document.lisp](../../code/page/document.lisp)
  （page-element 归一化钩子）、[protocol-nodes.lisp](../../code/document/protocol-nodes.lisp)
  （shape validator 注册）、[transaction.lisp](../../code/document/transaction.lisp)
  （块编辑后重新校验，失败回滚）、[document-session-edit.lisp](../../code/base/document-session-edit.lisp)
  （粘贴能力检查与 re-id）。
- 求值与 GUI：[eval.lisp](../../code/gui/clim-esa/eval.lisp)
  （`eval-form-noninteractive`、`%eval-form-now :capture-p`）、
  [code-cell-commands.lisp](../../code/gui/clim-esa/code-cell-commands.lisp)
  （输出捕获、队列、Lisp runner、命令）、[eikonal-mode.lisp](../../code/eikon/eikonal-mode.lisp)
  与 [mode-document.lisp](../../code/mode/mode-document.lisp)（`:code.execute`）、
  [document-block-actions.lisp](../../code/gui/clim-esa/document-block-actions.lisp)
  （嵌套源码复制）、[document-structure-code.lisp](../../code/gui/clim-esa/document-structure-code.lisp)
  （嵌套源码改语言）、[word-boundary.lisp](../../code/gui/clim-esa/base/word-boundary.lisp)
  （代码格源码词边界）、[document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp)
  （文档脱离时取消队列）、[tree.lisp](../../code/markdown/tree.lisp)
  （Markdown 写出拒绝代码格/输出）。
- 文档与探针：[eikon-mode.md](../eikon-mode.md)、[permissions.md](../permissions.md)、
  [mode-system.md](../mode-system.md)；新探针
  [check-code-cell.lisp](../../code/eikon/tests/check-code-cell.lisp)、
  [check-code-cell-exec.lisp](../../dev/probes/check-code-cell-exec.lisp)、
  [check-code-cell-frame.lisp](../../dev/probes/check-code-cell-frame.lisp)。

**验证**：

- `make test`：388 项核心检查，失败 0；`TEST-OK`。
- `make test-markdown`：7 个 Markdown 检查文件全部通过。
- `make doc-refs`：通过，0 项失败。
- `sbcl --non-interactive --load code/eikon/tests/check-code-cell.lisp`：31 项，失败 0。
- `sbcl --non-interactive --load dev/probes/check-code-cell-exec.lisp`：36 项，失败 0
  （含未设 `:timeout` 的 16 秒格、超时、全局 Stop、文档取消、FIFO、跨文档串行、
  包状态、output 上限、多值、删除格结果丢弃、输出事务/撤销）。
- `sbcl --non-interactive --load dev/probes/check-code-cell-frame.lisp`：22 项，失败
  0（离屏 frame；含两张命令表的 `C-c C-c` 解析、运行/清空/撤销/改语言/复制/插入/
  run-all 命令、慢格期间 frame 仍执行命令，并写入离屏截图）。

**说明/遗留**：

- 运行开始不写 document；输出替换是一条可撤销的 document 事务，但撤销/关闭不回滚
  Lisp 镜像里的定义与副作用。
- 首版只支持顶层代码格、Common Lisp 与文本输出；不同文档的求值受宿主 image 写锁约束，
  在首版按全局串行处理。
- 本次未创建 git commit（工作区已有其他未提交改动）；改动留在当前工作树。

## 8. 二次审查（2026-12-23）

**结论**：初版三个探针 31+36+22 全过，但源码编辑主路径存在用户可见缺陷；还有页面
stream 校验、运行态呈现和验收证据缺口。NB1 退回 `in-progress`，由 NB1.3 收口。

**已确认问题**：

- 代码格源码插入丢属性：新建空代码格键入首字符、Enter 后新行键入、多行粘贴时，
  新 text-run 为 `nil` 属性；原因是跨行重建用无属性 `make-text-run`，零偏移插入
  直接 `document-insert`，且用户键入只传字符串。样式上下文依赖 `:code-block`
  计算等宽/行高，排版会退回正文；保存重开又被页面归一化修回，掩盖缺陷。
  审查探针输出：空代码格键入 `((:TEXT "x" NIL))`；粘贴 `x\ny` 两个插入 run 均
  `NIL`；EOL Enter 后键入 `b` 亦 `NIL`。
- `:code-output` 的 `:stream :bogus` 页面当前正常载入，不成为只读占位；
  `%validate-code-cell-attributes` 未校验 `:stream`。
- 运行态没有生产界面消费；`code-cell-run-status` 只有定义与探针使用，界面只显示
  排队和完成消息。
- 普通 `.eikon` `:code` 块载入后 text-run 仍无 `:code` / `:code-block`，与 §1.1
  的现状判断一致但未在本任务收口。
- runner 实际接口是三路 stream 加返回 `:printed`，取消靠中断登记 worker；与 §3.3
  的输出回调/取消句柄描述不一致。

**验收/探针缺口**：只读运行拒绝、`run-all` 多格确认与顺序、关闭一份文档不破坏
另一文档队列、错误输出 face 均无正式探针；错误输出 face 实测已有 `:face :error`。
二次审查当时未改生产代码，只回写任务与索引。

**NB1.3 收口（2026-12-23）**：

- 代码格源码插入路径统一继承代码属性：tree 后端按位置找到所在 `:code` 块，为插入
  的 text-run 补 `:code` / `:code-block`；同 run 重建、跨行重建保留插入节点属性；
  普通 `.eikon` `:code` 块也走页面归一化补属性。
- 页面/节点校验拒绝未知 `:code-output :stream`；运行开始时向 frame 发送“正在运行”
  消息；`run-all` 拆出确认参数，便于验证多格确认、顺序与取消。
- 回归探针：模型 39、求值 49（含 NB2.1 结构化结果用例）、离屏 frame 23，失败 0；
  `make test` 388 项核心检查、
  失败 0；`make test-fast` 539 项、失败 0；`make doc-refs` 通过。
- 状态回到 `completed`（待效果确认）。
