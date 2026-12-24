# NB2 eikonal.loom 的 Loom 代码格与文档集成

> 状态：`completed`（待效果确认）（2026-12-23 立案；2026-12-23 审查补充会话包
> 口径；2026-12-23 NB2.0–NB2.2 实现完成）。
> 来源：作者 2026-12-23 在 NB1 代码格完成后提出 "eikonal.loom 应该充分利用这个代码框"，
> 随后要求重新思考 eikonal.loom 应如何用 loom 库、如何充分利用 eikonal 文档，并把
> 规划写进 eikonal tasks。立案时只规划，实现见 §7。
> 范围：eikonal.loom 接入 NB1 `:code-cell`：`:language "loom"` runner、显式
> Context/假设、Loom 表达式与公式结果的结构化输出、`.eikon` 作为 Loom notebook 的
> 保存与重跑。保持 eikonal.loom 可选、核心不依赖 loom。
> 不做：core → loom 依赖；新的文本/Maxima parser；把每个 loom 操作重新包一层
> M-x 命令；持久化 loom DAG/Context；自动运行或 agent 自动运行；首版不承诺矩阵/
> 张量/级数的结构化渲染；改变普通公式命令和 Markdown 代码格边界。
> 相关：[NB1-code-cells.md](NB1-code-cells.md)、
> [eikonal.loom README](../../../eikonal.loom/README.md)、
> [eikonal.loom PLAN](../../../eikonal.loom/PLAN.md)、
> [operations.lisp](../../../eikonal.loom/operations.lisp)、
> [input.lisp](../../../eikonal.loom/input.lisp)、
> [writer.lisp](../../../eikonal.loom/writer.lisp)、
> [assumptions.lisp](../../../eikonal.loom/assumptions.lisp)、
> [loom context 文档](../../../loom/docs/context.md)、
> [loom api 文档](../../../loom/docs/api.md)、
> [code-cell.lisp](../../code/code-cell/code-cell.lisp)、
> [code-cell-commands.lisp](../../code/gui/clim-esa/code-cell-commands.lisp)、
> [eval.lisp](../../code/gui/clim-esa/eval.lisp)、
> [eikonal-document.lisp](../../code/eikon/eikonal-document.lisp)、
> [page-codec.lisp](../../code/page/page-codec.lisp)、
> [eikon-mode.md](../eikon-mode.md)、
> [document-model.md](../document-model.md)。

## 0. 一句话

让 `.eikon` 成为 Loom notebook：代码格是 Loom 的计算源，公式节点是 Loom 结果的
文档表示，文档保存源码和可重跑的结果；不是让 eikonal.loom 继续扩张 M-x 操作清单。

## 1. 现状（2026-12-23）

### 1.1 NB1 已有的代码格设施

- `:code-cell` 是顶层复合块：第一个 `:code` 源码块，其后零个或多个 `:code-output`
  块；带 `:id` / `:session` / 可选 `:timeout`，页面读取时校验/归一化
  （[code-cell.lisp](../../code/code-cell/code-cell.lisp)）。
- runner 注册表在 `eikonal.code-cell`；当前注册了 `"lisp"` 和 `"common-lisp"` 两个
  别名，指向同一个 Lisp runner。语言查不到 runner 时，运行时把错误写进代码格
  （[code-cell-commands.lisp](../../code/gui/clim-esa/code-cell-commands.lisp)）。
- 代码格在 per-document FIFO 的 worker 线程里求值，frame 线程只负责把结果作为一次
  document 事务写回；有输出上限、取消、可选格超时，缺省没有 15 秒 watchdog。
- `:session` 是**代码格会话名**，不是 eikonal 文档会话对象。NB1 的 document state
  把 session 名映射到 Lisp 包名；缺省是 `CL-USER`，`in-package` 可以改变后续格
  的读入/求值包。
- runner 先读完整格的全部顶层 form 再求值（`*read-eval*` 关闭）；读入错误使整格
  不求值。因此包/符号必须在读入前就存在；在当前 cell 里先 `asdf:load-system` 再写
  新包的符号前缀会读入失败。
- 代码格输出目前只有文本 run + line-break（`make-code-output-block` 和
  `%code-cell-output-blocks`）。`%code-cell-output-blocks` 先按捕获顺序装
  stdout/stderr/trace，再接 result。
- 文档模型上，`:code-output` 的 children 是普通节点；页/节点校验只额外禁止嵌套
  `:code-cell` / `:code-output`。也就是说，**输出块结构上可以放公式节点**，只是
  当前 runtime 和 maker 不产生它。
- runner 接收 `source` / `package` / `session` / `timeout` / 三个输出流 /
  `package-updated`；**拿不到当前文档、当前 cursor 公式或 eikonal 文档会话对象**。
  它不能直接修改 document；结果必须由 core 回 frame 线程写回。

### 1.2 eikonal.loom 当前的位置

- 主体是公式桥：`formula-tree` 节点 ↔ loom 表达式，严格线性 reader/printer，以及
  围绕光标处公式的 simplify/expand/factor/ratsimp/diff/integrate/solve/eval-numeric
  命令和 `-insert`/`-show` 变体
  （[eikonal.loom README](../../../eikonal.loom/README.md)、
  [operations.lisp](../../../eikonal.loom/operations.lisp)）。
- 严格线性输入是 eikonal.loom 自己的补充：loom 没有 reader；该 reader/printer 用
  于公式命令的文本输入和结果的线性输出，不是 Loom 的通用程序语言。
- 每文档假设/Context 存在 `session-loom-context` 的弱键表里，按 eikonal 文档会话
  对象索引；不随 `.eikon` 保存，镜像重启后丢失
  （[assumptions.lisp](../../../eikonal.loom/assumptions.lisp)）。
- eikonal.loom 是可选包，不自动加载，也不依赖代码格；没有 Loom 代码格 runner。
  公式命令目前在调用线程同步执行；长运算没有代码格那套后台队列/取消/超时。

### 1.3 loom 已有的能力

- 表达式 DAG、Context（假设、声明、定义域、分支策略、变量序等）、规范化、
  rewrite/推导记录、验证、符号矩阵/张量/特征分解/SVD/FFT 等可选系统；
  [loom context](../../../loom/docs/context.md)、[loom api](../../../loom/docs/api.md)。
- 用户入口既可以是 `loom` 包，也可以是 `loom.user` 那套 Lisp 风格 DSL；
  loom 本身没有字符串 reader/parser。
- 当前 eikonal.loom 只用了 loom 的一小部分；Context、声明、推导 trace、验证和
  可选系统基本只能绕开 eikonal.loom 直接调用。

### 1.4 缺口

没有 Loom 代码格 runner；没有结构化结果通道；代码格不能输出公式节点；代码格的
`:session` 与 eikonal.loom 的文档 session Context 没有桥；eikonal.loom 的假设状态
不是文档可重放的可见内容；eikonal.loom 仍是可选包但没有明确的代码格启动方式。

## 2. 目标与非目标

### 目标

- `.eikon` 中可以写 `:language "loom"` 的代码格；它用 Loom 的 Lisp DSL 和完整的
  loom API（Context、声明、rewrite/derive/verify、可选系统）计算。
- Loom 结果在条件允许时成为 **eikonal 公式节点**，作为代码格的 `:result` 输出；
  不能表达成公式的结果退回到文本，并保留 Loom 的 status/message/trace。
- 文档保存 source 与渲染后的结果；重新运行 setup/计算格即可重建，不把 loom 内部
  对象写进 `.eikon`。
- 上下文通过可见的 setup 格显式建立；不要让 notebook 的计算真相只存在于隐藏的
  会话弱表里。
- 代码格继续走 NB1 的 worker、队列、取消、超时、输出上限、frame 交接和事务撤销。
- 保留现有公式命令与严格线性 reader/printer：后者负责公式/文本互转，代码格负责
  完整 Loom 与脚本化计算。

### 非目标

- 不把 loom 或 eikonal.loom 变成 eikonal core 的依赖；不自动加载可选系统。
- 不新增 Maxima/TeX 字符串 parser；代码格仍是 Lisp，不发明第二种语言引擎。
- 不把每个 loom 操作都做成新的 M-x 命令；可组合/长运算/可选系统走代码格。
- 不持久化 loom 表达式 DAG、Context、推导对象或缓存。
- 不自动求值（打开/保存/导出/页面载入都不运行代码格）；不把运行命令放给 agent
  自动调用。
- 首版不承诺矩阵/张量/级数/极限的富结构渲染；先文本回退。
- 不把光标处公式偷偷注入代码格作为隐式输入；notebook 格应可重放。普通光标公式
  命令继续由现有 `loom-*` 命令负责。
- 不改变 Markdown 不能写代码格、普通 `:code` 不可执行等 NB1 边界。

## 3. 设计

### 3.1 定位与职责

把 eikonal.loom 当作三层之间的桥：

| 层 | 内容 | 职责 |
| :--- | :--- | :--- |
| eikonal 文档 | 文字、公式节点、`:code-cell`、`:code-output` | 阅读、保存、撤销、叙述、notebook 重放 |
| loom | 表达式 DAG、Context、重写/推导/验证、可选系统 | 计算 |
| eikonal.loom | 公式节点 ↔ loom 表达式、严格线性 reader/printer、Loom runner、结果格式化 | 互转与适配 |

公式命令继续做“光标处已有公式的点按操作”；代码格做“完整 Loom API、组合步骤、
setup/上下文、长运算和可选系统”。两者不是互相替代关系。

### 3.2 Loom 代码格 runner

- 建议语言名 `:language "loom"`。它是 Lisp runner 的 Loom 变体，不是新的解析器：
  - eikonal.loom 加载时调用 `eikonal.code-cell:register-code-cell-runner` 注册；
  - 读入前确保 `loom` 系统已加载，读入/求值使用能看见 Loom Lisp DSL 的 cell 包；
  - 使用 NB1 的非交互求值入口/worker 语义，先读完整格，保留 `*read-eval* nil`、
    运行错误停止后续 form、最后值作为结果；
  - 用 `package-updated` 把包变化写回 NB1 的 session 映射，不直接改 document。
- **读包**：NB2.0 固定为“一个 `:session` 名对应一个 Loom 会话包”：
  - 包同时提供 Common Lisp 和 Loom Lisp DSL，让格中可以直接写 `with-symbols`、
    `simplify`、`diff` 等名字；需要显式 Context 宏时仍写 `loom:with-context`
    等限定名。不能简单把 `loom.user` 加进 `CL-USER` 的 `use` 列表：它 shadow 了
    CL 的 `+` / `-` / `*` / `/`，会与 CL 冲突。NB2.0 用“CL + 从 `loom.user`
    复制可访问符号的 shadowing-import”建包（见 §7）。
  - 第一个 `:language "loom"` 格运行时，runner 创建或取得该 session 的 Loom 包，
    通过 `package-updated` 把它设为 NB1 的会话包；后续同 `:session` 的格（包括
    `:language "lisp"`）都在这个包里读写。包名不写进 `.eikon`，跨文档同名
    `:session` 共享该包，首版不做强隔离。
  - `:language "lisp"` 的 bootstrap 格只负责 `asdf:load-system "eikonal.loom"`
    这类加载动作；Loom 的 `*ctx*` / 辅助定义写在 bootstrap 之后的
    `:language "loom"` setup 格，避免它们留在 CL-USER、对 Loom 格不可见。
    混用同一 session 的 lisp 格在 Loom 格之后会进入 Loom 包，这一后果要在文档和
    探针里写明。
- **启动**：eikonal.loom 是可选的，核心不依赖它。`.eikon` 使用 Loom 代码格时，
  建议文档里放一个 `:language "lisp"` 的 setup 格：

  ```lisp
  (asdf:load-system "eikonal.loom")
  ```

  后续的 `:language "loom"` 格才会找到 runner。`run-all` 从文档顶部依次运行，
  setup 格必须在前面。没有加载时保持现在的“未知语言没有执行器”错误，不做隐式
  core → loom 加载。以后若要自动加载，应设计显式的系统/语言提供者机制，而不是
  core 特判 loom。
- **长运算**：Loom 积分/化简/方程等运行在 NB1 worker 中，可取消、可设 `:timeout`、
  受输出上限约束；不使用 `loom:repl` 那种从 stdin 读输入的 REPL。
- **可选系统**：由 setup 格按需 `(asdf:load-system :loom/matrix)` 等加载；eikonal.loom
  不把所有可选系统塞进默认加载。
- NB2.0 先返回**文本**结果；公式节点结果留给 NB2.1/NB2.2，避免第一步同时改
  core 的结果协议。

### 3.3 Context、会话与文档可重放性

- 建议 notebook 文档把 Context 写成可见的 setup 格：

  ```lisp
  ;; :language "loom" :session "analysis"
  (defparameter *ctx*
    (loom.kernel:make-context
     :assumptions '((:> x 0))))
  ```

  后续格用 `(loom:with-context *ctx* ...)` 或在 Loom API 中显式传 `:context`。
  `:session` 相同的格共享 Lisp 包，也就共享 `*ctx*` 和函数/宏定义。
- `session-loom-context` 继续作为公式命令的交互式每文档假设缓存，但**不把它当作
  notebook 的持久真相**。如果以后要让 `loom-simplify-formula` 等公式命令使用 setup
  格里的 Context，另设一个显式桥（例如“把某个格的值设为当前文档 Context”），不在
  本任务首版自动做。
- 代码格默认自包含：不读光标当前公式、不读未显式传入的文档状态，保证 `run-all`
  顺序可重放。需要把正文公式当输入时，把它的严格线性文本或 Loom 构造复制进
  代码格源；光标公式命令仍走现有 `loom-*`。
- 不把 loom Context 对象序列化进 `.eikon`；保存 `*ctx*` 的定义源码和必要公式，
  重新运行 setup 格即可重建。

### 3.4 结构化结果与公式输出

NB2.1 在 core 增加一个**通用的结构化 code-cell 结果通道**（不是 Loom 特判）：

- runner 的 outcome 除了 `:status` / `:printed` / `:condition` 外，可返回结果
  **文档节点**（或等价的 result blocks）；core 负责把它们放进 `:code-output`
  块，继续走 frame 线程交接、事务替换和撤销。
- 结果位置逻辑上等价于现在的 result 文本位置：stdout/stderr/trace 捕获块之后；
  不改变现有文本 runner 的输出顺序。Lisp runner 继续产生文本 `:result`。
- core 校验结果节点（至少不能借结果通道把嵌套 `:code-cell` / `:code-output` 放进
  输出）；所有节点替换仍是一次 document 事务。
- 现有 `:code-output` 块本来就是普通节点容器，因此不需要为代码格/公式另建 block
  kind；公式节点进入 `:code-output` 的 `:stream :result`。

NB2.2 由 eikonal.loom 提供 Loom 值 → 文档节点的格式化：

- **raw Loom 表达式**作为最后值时，尝试
  `loom-expression-to-formula-node`；
- **`eikonal.loom:operation-result`** 则同时考虑 status/expression/message/trace：
  `:status :ok` 且表达式可写时生成公式；非 `:ok` 不当成 Lisp 运行错误（除非 Lisp
  本身抛错），用文本/状态显示，不写半截公式；
- `:all`、空 `:mlist`、惰性 `%integrate`/`%limit`/`%diff`、不支持 head/ROOTOF
  等走文本回退，并保留状态/消息；
- 矩阵/张量/级数/极限等首版用文本回退；以后可以映射到 table/matrix 公式或文档
  节点；
- 公式输出是普通文档内容：可以用现有公式命令进一步化简，也可以选中/复制、
  保存到 `.eikon`、再由下一次运行替换；
- formula writer 失败时不写 partial formula；显示文本与 status。公式输出也必须有
  规模上限/资源边界，不能绕过 NB1 的输出上限或生成无界文档节点；具体上限在实现时
  定。

公式结果的页面 roundtrip、`requires`（公式可能引入 `eikonal.math` provider）和
Markdown 边界要单独验证；代码格写 Markdown 仍按 NB1 明确失败。

### 3.5 `.eikon` 作为 notebook 的保存与重放

- 文档保存：叙述文字、普通公式、代码格源码、渲染后的输出（公式/文本/状态/trace）。
- 文档不保存：loom DAG、Context、推导对象、弱表状态；它们由 setup/计算格重建。
- `run-all`：setup 格（加载系统/上下文） → 计算格 → 公式结果。依赖外部系统的
  document 不是无条件自包含；系统缺失时应在结果里给出可读错误。
- 输出是快照，不是动态链接：重新运行会替换该格的输出块（一次撤销）；用户手改
  输出公式就是普通文档编辑，不会自动标记计算过期。
- 代码格仍只允许顶层、只由用户显式运行；打开/保存/导出/页面载入不执行。只读页面
  不能运行。`:id` / `:session` / `:timeout` 语义沿用 NB1。
- 不把 loom 放进 `.eikon` 页面求值/页面操作符白名单；文档的静态页面语义不变。
- 输出的公式节点如果被现有公式命令处理，继续走公式替换/插入/undo 事务；不引入
  第二套公式真相。

### 3.6 与现有公式命令、严格线性 reader 的关系

- 保留现有 `loom-*` 公式命令、`M-l` 键、严格线性 reader/printer、`-insert`/`-show`
  和 `formula-to-loom-expression` 等公开入口；它们服务“光标公式”与文本互转。
- 不再为补齐 loom 的矩阵、级数、极限、验证等能力逐个增加 M-x；这些通过代码格
  直接用 loom API 完成，避免命令矩阵长期追着 loom 版本跑。
- 不新增运行键：Loom 代码格沿用 NB1 的 `C-c C-c`、run-all、中断、清空、插入格
  命令。若要插入模板/送公式到格，可作为后续便利命令，不进入首版核心目标。

### 3.7 安全、依赖与边界

- eikonal.loom 继续是可选的；eikonal core 不依赖 loom/eikonal.loom。Loom 代码格
  运行的是任意 Common Lisp 代码（包括加载系统/调用宿主环境），信任级别与
  `lisp-eval` 相同，不是沙箱。
- 运行命令继续是用户显式触发；不自动运行，不把运行命令设为 agent-callable。
  只读页面拒绝运行；输出由 frame 线程通过 document 事务写回，worker 不直接改文档。
- `eikonal.loom` 的 ASDF 依赖若需要直接调用注册函数，应显式声明
  `eikonal.code-cell`（不能仅靠 editor 的传递加载）；core 仍不反向依赖 loom。
- `:session` 的 Lisp 包状态、定义、`*ctx*` 不持久化到 `.eikon`；重启后靠 setup
  格重建。代码格有输出上限/超时/取消；结构化结果另加规模边界。

## 4. 切片与验收（默认顺序执行）

### NB2.0 Loom 代码格 runner（eikonal.loom 侧，先做）

范围：

- eikonal.loom 注册 `:language "loom"` runner；读入/求值使用 Loom cell 包和
  NB1 worker；返回文本结果（Loom 表达式用线性文本打印，`operation-result` 显示
  状态/消息）。
- 给出 setup 格加载 eikonal.loom 及其使用文档；不自动加载、不改 core。

验收：

- 一个 `.eikon` 有 `:language "lisp"` 的 `(asdf:load-system "eikonal.loom")`
  setup 格和其后的 `:language "loom"` 格；后者能运行 `loom:with-symbols` /
  `loom:diff` / `loom:simplify` 等 Loom Lisp，stdout/result 落在 `:code-output`
  文本块。
- 同一 `:session` 的两个格共享定义和包状态；没有把 `eikonal.loom` 包符号提前
  读入的读入错误（runner 在读入前已确保 loom 存在）。
- bootstrap lisp 格加载 eikonal.loom 后，后续 loom setup 格定义的 `*ctx*` 能被
  同 session 的 loom 计算格读到；同 session 的 lisp 格在 Loom 格之后进入 Loom
  包，包/符号可见性与文档一致。
- 未加载 eikonal.loom 时 `"loom"` 语言仍然明确报找不到执行器，不回退成 Lisp
  运行；setup 格后则成功。
- 长 Loom 运算通过现有 worker 执行，可取消/超时；`lisp`/`common-lisp` runner、
  现有公式命令和 NB1 行为不回退。
- 至少一个无头 runner 探针；GUI 路径若被改动需离屏 frame 证据（NB2.0 预期不改
  命令，可复用 NB1 入口）。

### NB2.1 core 的结构化 code-cell 结果协议（通用，不认识 loom）

范围：

- core 扩充 runner outcome / 输出构造，使 runner 可以返回结果文档节点；捕获
  文本流、输出顺序、交付、事务和撤销语义保持兼容。
- core 校验结果节点；提供测试用 runner/节点探针，不写任何 loom 逻辑。

验收：

- 一个测试 runner 返回结果节点（先用普通文本/测试节点），被写成 `:code-output`
  `:result` 块；重新运行替换旧输出、一次撤销；worker 不直接改文档。
- 内置 Lisp runner 的结果文本/顺序/上限不变；没有结构化结果的现有代码格行为
  不回退；非法结果节点（含嵌套代码格/输出）被拒绝并回滚。
- 结果节点在 `.eikon` 写读中保持节点类型与内容；不影响普通公式页。

### NB2.2 eikonal.loom 的公式结果与状态/trace 输出

范围（依赖 NB2.1）：

- Loom runner 把 raw Loom 表达式和 `operation-result` 转成公式节点/文本/状态/
  trace 输出；writer/status 失败走文本回退。
- 公式节点进入 `:code-output :result`；更新 eikonal.loom 和 eikonal 的
  eikon-mode/loom 文档。

验收：

- Loom 代码格的公式结果在离屏 frame 中按公式排版（有截图/探针证据），不是带
  引号的字符串；公式节点可被现有公式命令继续处理。
- 保存重开仍保留公式节点（页面 roundtrip）；重跑的输出替换是一次撤销事务。
- `:status :ok` 的表达式出公式；非 `:ok`、惰性/不支持结果出文本 + 状态，不写
  partial formula；trace 不被丢弃；矩阵/张量文本回退符合当前范围。
- 输出/结果节点规模有边界；code cell 写 Markdown 仍失败；NB1 及 NB2.0 行为
  不回退。

### 未承诺后续

- 让现有 `loom-*` 公式命令与 setup 格里的 notebook Context 共享；
- 矩阵/张量/级数/极限的富结构或 table 输出；
- 自动加载可选 Loom 系统 / 文档页级 Loom provider；
- 把光标公式送达代码格、或代码格到正文的显式公式插入命令；
- 输出过期标记、流式结果、长运算与现有公式命令共享后台队列。

## 5. 待确认（默认推荐）

1. 语言名用 `"loom"`（标准 Lisp runner 继续叫 `"lisp"` / `"common-lisp"`）；
   eikonal.loom 注册后由 setup 格显式加载，**不在 core 自动加载 Loom**。
2. 每个 `:session` 名由一个 Loom 会话包承载，包同时提供 CL 与 Loom Lisp DSL；
   首次 Loom 格切换该会话的 NB1 包。bootstrap lisp 格只加载系统，Context/辅助
   定义写在 Loom 格；同名跨文档共享该包，不做强隔离。
3. raw Loom 表达式和 `operation-result` 自动转公式/状态；不能写成公式的结果
   文本回退，不静默丢状态；矩阵/张量首版文本。
4. Context 以可见 setup 格和显式参数为主；`session-loom-context` 保留给公式
   命令，不自动进入 notebook 文档真相。
5. 结构化结果只作为通用 core 能力；公式节点落在现有 `:code-output :result`，
   不新增 block kind、不新增页面操作符、不在页面载入时运行 Loom。
6. 保留公式命令和严格线性 reader/printer，不继续为每个 loom 功能增加 M-x。
7. 执行仍是显式用户动作；任意 Lisp 信任级别、只读页面拒绝、agent 不自动运行。

## 6. 记录

- 2026-12-23：立案（`design`，未开工）。按作者要求把 eikonal.loom 使用代码格和
  eikonal 文档的规划写进 tasks；新增本页并在 [tasks/README.md](README.md) 登记。
  只做规划，不改生产代码、未开探针。
- 2026-12-23：审查后补充会话包口径。明确一个 `:session` 对应一个 Loom 会话包、
  首个 Loom 格切换 NB1 会话包、bootstrap lisp 格只加载系统、Context/辅助定义写在
  Loom setup 格；原“包命名与隔离在实现时确认”改为固定口径，并补相应验收。
- 2026-12-23：NB2.0–NB2.2 实现完成并验证，见 §7；状态改为 `completed`
  （待效果确认）。

## 7. 实现记录（2026-12-23）

**状态**：`completed`（待效果确认）。

**完成范围**：

- NB2.0：`eikonal.loom/code-cell.lisp` 注册 `:language "loom"` runner；按
  `:session` 建一个同时提供 CL 与 Loom Lisp DSL 的会话包；首个 Loom 格切 NB1
  会话包；bootstrap lisp 格只加载；未加载时仍报找不到执行器，不回退 Lisp。
- NB2.1：core 增加通用 `:result-nodes` runner outcome 和
  `make-code-result-block`；结果节点写入 `:code-output :result`，有 `:result-nodes`
  时忽略 `:printed`；非法结果（含嵌套 code-cell/code-output）被拒绝、整次输出
  不写回；内置文本 runner 不变。
- NB2.2：Loom 表达式与 `operation-result :ok` 表达式写成公式节点（
  `loom-expression-to-formula-node` + `make-math-formula :display`）；表达式超过
  4096 节点、惰性/不支持 head、非 `:ok`、空解集等回退线性文本并保留状态/消息；
  trace 写进 `:trace` 输出；公式结果 `.eikon` 写读保留公式并推导
  `eikonal.math` provider。

**主要改动**：

- [eikonal.loom/code-cell.lisp](../../../eikonal.loom/code-cell.lisp)（新）：
  Loom runner、会话包、结果格式化与公式转换。
- [eikonal.loom/eikonal.loom.asd](../../../eikonal.loom/eikonal.loom.asd)：显式
  依赖 `eikonal.code-cell` 与 `eikonal.editor`，加载 `code-cell.lisp`。
- [code-cell.lisp](../../code/code-cell/code-cell.lisp)：导出
  `read-code-cell-forms` 与 `make-code-result-block`；后者校验结果节点。
- [code-cell-commands.lisp](../../code/gui/clim-esa/code-cell-commands.lisp)：
  结构化结果交付、非法结果整体拒绝、运行开始消息。
- [check-code-cell.lisp](../../../eikonal.loom/tests/check-code-cell.lisp)（新）：
  Loom runner/setup/会话包/公式/trace/页面 roundtrip 检查。
- [check-loom-code-cell-frame.lisp](../../dev/probes/check-loom-code-cell-frame.lisp)
  （新）：离屏 frame 公式结果证据。
- 文档：[eikonal.loom README](../../../eikonal.loom/README.md)、
  [eikon-mode.md](../eikon-mode.md)、`eikonal-package.sexp` 摘要。

**验证**：

- 模型 39、求值 49（含 7 项结构化结果）、NB1 离屏 frame 23，失败 0。
- 新 Loom 检查 16 项，失败 0；Loom 离屏 frame 8 项，失败 0；截图
  `.scratch/loom-code-cell-frame.ppm`（源格 + 公式 `2 * X`）。
- Loom 包 `make test` 通过；`make test` 388 项核心检查、失败 0；
  `make test-fast` 539 项、失败 0；`make doc-refs` 通过。

**说明/遗留**：

- eikonal.loom 仍是可选包，core 不依赖 loom；`.eikon` 文档用 Loom 格时仍需
  bootstrap 格显式加载。
- 同名 `:session` 的 Loom 包跨文档共享，不做强隔离；同一 session 的 lisp 格在
  Loom 格之后进入 Loom 包。
- 公式输出有 4096 个 Loom 表达式节点的上限；矩阵/张量/级数等仍走文本。
