# UD3 eikon 文档模型统一

> 状态：**design（2026-12-14，未开工）**。用户 2026-12-14 口径：**不考虑历史兼容**。
> 2026-12-14 按审查修订：补 §2.9 边界与归属决定；UD3.1 拆为 UD3.1a/1b/1c；
> 验收改按系统闭包与协议判定。
> 开窗时一次只做一个 §3 切片，按 §4 验收，完成在 §6 记账。

## 1. 为什么

现行文档一直写「一份 document 模型，`.md` / `.eikon` 是两种 codec」，但实现里
模型并没有真正统一：

- 核心有 `eikonal.document` 协议、`eikonal.page` 的页面元素 ↔ 节点规范映射、
  `eikonal.typesetting` 通用排版；`eikonal.eikon` 是 `tree-document` 的
  `eikon-document` 子类 + `.eikon` codec + 编号/引用/文档级策略。
- 核心仓的 `eikonal.export/latex` 反向依赖可安装包 `eikonal.eikon`
  （[eikonal.export.asd](../../code/export/eikonal.export.asd)）。
- markdown 包又定义自己的 `markdown-tree-document` 与 `markdown-document`
  （[tree.lisp](../../../eikonal.markdown/tree.lisp)、
  [markdown-nodes.lisp](../../../eikonal.markdown/markdown-nodes.lisp)），
  文档模式并不是 eikon 文档。
- 迁移前六个可安装包里，eikon 是完整文档模式的归属，math 已经只是对象提供者
  （清单无 mode/file-type，[eikonal.math.asd](../../code/math/eikonal.math.asd)），
  但它的 TeX 引擎与文档模型的所有权关系没有在仓库/系统层面定下来。
- 表格和代码块现在被拆成两套：core 已有通用 `:table` / `:table-row` /
  `:table-cell` / `:code` 块与 `table-*` / `code-*` 命令，markdown 包却又定义
  `markdown-tree-insert-table-row` / `com-markdown-tree-insert-code-block` 等一套；
  它们应该是 eikon 文档模型的基础能力，不是 markdown 的专有能力。

用户 2026-12-14 决定：**eikonal 内部的文档模型统一为 eikon（即 document 模型）；
eikonal.eikon 与 math 收进 eikonal 仓；math 像 image 一样是提供数学对象的可选
子系统；markdown 等格式包把文件解析成 eikon 文档。**

## 2. 目标设计

### 2.1 口径

- **一份模型**：`eikon-document` 是唯一文档模型；格式只提供 codec/mode，不再有
  `markdown-tree-document` 这种平行文档类。
- **一个原生格式**：`.eikon` 是模型的原生序列化；格式/模型版本随 core 版本。
  页面仍是可执行 Lisp（`read` + `eval`，`*READ-EVAL*` 关），不改变安全边界。
- **排版分层**：通用排版（盒/glue、断行、行/页、查询）归 core 的 eikon 文档栈；
  **TeX 数学引擎留在 math**（[typesetting/README.md](../../code/math/typesetting/README.md)），
  公式通过 `inline-object-typeset-box` 协议接入通用排版。
- **不另立第二份真相**：文档内容只在 eikon 文档树里；mode/codec 私有状态
  （例如 `.md` 的 source 文本）挂在同一文档/mode 上，不复制节点、事务、序列化语义。

### 2.2 基础块能力（表格、代码块、折叠等）归 eikon

标题、列表、引用、**代码块、表格（table/row/cell）** 是文档模型的基础块词汇，
不是某个格式包的能力：

- **模型**：这些块的 kind、属性与不变量（表格的行/列/单元格、代码块语言、
  `:edited` 等）属于 `eikonal.document` / `eikonal.eikon`；表格的插入/删除行列/
  排序、单元格导航、代码块插入与语言切换是 eikon 通用操作与命令。
- **收口**：表格行/列/单元格与代码块的模型、纯操作（行列增删排序、单元格导航所需
  的关系查询、代码语言切换）归 `eikonal.document`；`eikonal.eikon` 的插入编排与
  GUI 命令层
  （`eikonal.editor.surface`，属 core 必载闭包）只做 presentation/选区包装，命令名
  保留。core 现有的 `table-*` / `code-*` 与 eikonal.eikon 的
  `eikon-insert-table` / `eikon-insert-code` 收成一套，插入/结构/导航都走同一组
  操作，不再有 markdown 专属的表格/代码结构命令；标 `:edited`、保留/重建原始
  源码是 codec 的写回细节，留在 markdown 等格式包。
- **版面**：表格布局/绘制、代码块的框与语言区是通用排版/绘制能力（core 的
  `eikonal.typesetting*` / eikon 文档栈），不依赖 markdown、math、image、sketch。
- **可用性**：只加载 core 必载闭包（含 `eikonal.editor.surface` 的命令入口，见
  §2.9）时，就能在 `.eikon` 里插入、编辑、导航、保存表格和代码块；markdown 等包
  只负责把这些块解析/写回自己的文件语法。
- **折叠**：块折叠是 eikonal 文档栈的基础能力，不是 markdown / chat 的专利。
  已有机制是纯 CL 的 `eikonal.fold`（状态/分组）+
  `code/gui/clim-esa/base/block-fold.lisp`（`eikonal.editor.base` 的
  `block-foldable-p`、隐藏范围与 surface 命令），所有树文档共用；markdown 等格式包
  不自己实现折叠。当前可折叠的是 heading / list-item；UD3.1c 把写死的 kind 分支
  收成通用的可折叠块/适配器协议（kind/属性给出可折叠性、key、隐藏范围、摘要/头部），
  code/table/quote 与聊天过程组的适配器后续只注册、不按格式或聊天特例分支。
- **折叠状态不是文档内容**：折叠属于会话的 view state，key 用 `:block-id` 或块对象；
  同一文档的不同窗格可以各折各的；不写进 `.eikon` / `.md`，不进 undo、不进序列化。
  `eikonal.fold` 保持纯 CL、无 document / CLIM 依赖的通用机制。

### 2.3 系统归位（最终形态）

| 系统 | 归属 | 加载 | 职责与约束 |
| :--- | :--- | :--- | :--- |
| `eikonal.document` | core 必载 | 是 | 节点、位置、区间、注解、事务、undo；不依赖 CLIM/排版 |
| `eikonal.api` / `eikonal.editor.api` / `eikonal.package` | core（随闭包） | 是 | 公共 API、编辑器命令/宿主 API、运行时包注册表；`eikonal.eikon` 依赖它们，故包系统也是 core 闭包的传递依赖（`EIKONAL_PACKAGES=0` 只关启动自动加载，见 §2.9.1） |
| `eikonal.typesetting` + `.typesetting.clim` | core 必载 | 是 | 通用盒模型、断行、布局、查询、编号几何；只依赖文档协议 |
| `eikonal.eikon` | core 必载 | 是 | 唯一文档模型、`.eikon` codec、基础块（标题/列表/引用/代码块/表格）与通用结构操作、编号/引用/文档级策略；不引用 math/image/sketch |
| `eikonal.fold` + 文档块折叠（`code/gui/clim-esa/base/block-fold.lisp` + surface 命令） | core 通用机制 | 是 | 展开状态、相邻分组、隐藏范围、折叠命令与标记；UD3.1c 起为可折叠块适配器协议；只认 eikonal 块、不认格式；状态是 view state，不进文档/序列化 |
| `eikonal.eikon.generic` / `.book` | core | 按需（样式） | generic/book 样式与生成块；依赖 `eikonal.eikon` |
| `eikonal.math` + `.base` | core 仓内可选子系统 | 应用默认开、core 必载闭包不加载 | 公式/数学环境对象、TeX 引擎、符号/度量、LaTeX/MathML 导入导出、结构编辑；系统名与包名保留 |
| `eikonal.image` / `eikonal.sketch` | core 仓内可选子系统 | 同上 | 图片对象/provider、sketch 动画；随 eikonal.eikon 的合并一起入库 |
| `eikonal.export` / `.export/latex` | core 按需系统 | 按需 | 可依赖 eikon 模型与内容子系统，但不得被 core 必载系统依赖 |
| markdown / latex / pdf / ebib | 同级 checkout、可安装包（4 个） | 包系统 | 只依赖 eikonal 文档模型/公共 API；markdown 解析成 eikon 文档，保留自己的 codec 与 source 模式 |

依赖方向只有一个：`eikonal.document` → 通用排版/渲染协议 → `eikonal.eikon` →
内容子系统与外部包。**core 必载闭包不得出现 math/image/sketch/markdown 的编译期
包限定引用或 ASDF 系统依赖（运行期可选接入见 §2.9 的允许清单）。**

### 2.4 加载与分发

- 可安装包从 **6 个** 变 **4 个**（markdown / latex / pdf / ebib）；
  `eikonal.eikon` 与 `eikonal.math` 的安装清单取消，系统与 Lisp 包名保留为最终名。
- eikonal 仓内的 `eikonal.math` / `eikonal.image` / `eikonal.sketch` 是**内容子系统**，
  不再是包；`eikonal.eikon` 已属 core 必载（§2.9.1），不是内容子系统。应用入口
  （`run.sh`）默认加载内容子系统的完整列表；core 必载入口不加载它们。需要最小
  镜像时提供应用层显式开关（UD3.1b 开窗时定名，默认开；写进 run.sh 用法/README
  与验收），headless 验收直接装载 core 必载闭包。math 在 UD3.2 入库前仍由包系统
  装载；内容开关对 math 的控制在 UD3.2 并入同一开关。
- `code/eikon/` 连同 `image/`（`eikonal.image` / `eikonal.sketch` 源码）一起迁入
  `code/eikon/`；`code/math/` 源码迁入 `code/math/`。这两个 image/sketch 系统名
  保留，但属可选内容子系统，不随 core 必载闭包装载。
- 迁移顺序：先在原 checkout 解耦并改归属（UD3.1a），再目标先加、源后删
  （UD3.1b/UD3.2），最后删 checkout。pin 同步只涉及 clim/harness/eikonal 自身；
  eikon/math 不是 pin 对象，改为同步 `dev/package-workspace.lisp` 名单和包发现
  探针。旧 checkout 迁完后不再参与构建；同级 checkout 只剩四个包。
- 剩余四个包的包清单、版本、包级 `:requires` 照旧；它们需要的 ASDF 系统依赖与 API
  变化直接改（例如 markdown 需要新增对 core 内 `eikonal.eikon` 的系统依赖，不新增
  不存在的 eikon/math 包清单条目），不保留旧别名。

### 2.5 排版边界

- eikonal 文档栈拥有通用排版内核 `eikonal.typesetting`（盒/glue、固定度量协议、
  断行、行/页布局、content-line/query、编号几何）。
- math 继续拥有 TeX 数学排版：`mlist_to_hlist`、noad、间距/风格、定界符增长、
  CM 度量、符号表。**不把 TeX 引擎搬进 eikonal。**
- 本轮**不合并**通用文本盒与 TeX 盒两套 IR；公式仍由 math 生成 TeX 盒，经行内对象
  协议转成文档排版盒。将来若要抽通用盒原语另开任务。

### 2.6 markdown 统一

- markdown 的解析产物直接是 eikon 文档；删除 `markdown-tree-document` /
  `markdown-document` 两套类及其重复的树事务/序列化代码。`eikonal-document` 类留在
  core 的 `eikonal.eikon`；markdown 的 ASDF 系统新增对它的依赖（包清单不加
  `:requires`）。
- `.md` 的 source 模式保留（文本即真相、源保真回写，G6）；document 模式以
  eikon 树为真相。两种模式共用 eikon 的节点/事务/查询，markdown 只保留自己的
  parser、writer、mode 命令和 source 状态；文档实例一律是 `eikonal-document`，
  模式/格式按 format/mode 判断，不用类的 `typep` 猜 `.eikon`/`.md`。
- 预览/行级装饰若需要扁平节点，用一次性的 `eikonal.document:simple-document` 实例
  （由 markdown 的投影函数生成，不定义 markdown 专属文档类、不落盘、不进入文档
  模式）；内容真相仍只有 eikonal 树。
- markdown 仍是可安装包，不是内容子系统；它依赖 eikonal 的文档模型，不反向被
  core 引用。
- 删除 markdown 自己的表格/代码/标题/引用/列表结构命令
  （`com-markdown-tree-insert-code-block`、`markdown-tree-insert-table-row`/`-column`、
  `markdown-tree-insert-block`、`com-markdown-tree-insert-heading`/`-quote`/`-list-item`
  等），统一走 eikon 通用命令；markdown 只保留这些块的解析、写回与 source 模式
  细节。
- markdown 不定义自己的折叠；表格、代码块等块在文档模式下的折叠与 `.eikon`
  走同一套 core 块折叠。

### 2.7 明确不留历史兼容

- 不保留 `eikonal.eikon` / `eikonal.math` 的可安装包形态、安装目录迁移、
  selected 条目迁移、旧版本约束或旧 API 别名。
- 不保留 `.eik` 回归路径，不保留 `markdown-tree-document` 兼容层，不保留第二套
  文档类做迁移桥。
- 上表的系统名/包名就是最终名；迁移期间不新增「旧名 → 新名」的 shim。
- 用户目录里旧的 `eikonal.eikon-*` / `eikonal.math-*` 安装目录不迁移，直接清掉。

### 2.8 聊天内容统一到 eikon 文档投影

- **现状/起点**：聊天已有 `message-node` 投影（`code/chat/message-node.lisp`）与
  markdown 运行期 provider；`chat/fold.lisp` 已实现当前「运行中每条各自成项、收尾
  并串」规则。本轮不是从零写投影，而是把 chat 侧的标准块转换/着色/分组收回到
  eikonal/markdown，过程组改用 UD3.1c 的通用折叠协议；现有 `message-node`/chat
  折叠代码的去留逐文件列进 UD3.5 结果。
- **聊天转录是只读的 eikon 文档投影，不是第二份内容真相**：会话/消息对象仍是
  对话内容的存储；转录文档只负责呈现，不写回 `.eikon`，也不把会话记录变成文档。
- **正文**：聊天文本仍由 markdown 包解析成 eikon 文档；解析之后的标准内容全部用
  eikon 基础能力（标题/列表/引用/代码块/表格/行内富文本/链接/折叠/选择查询）。
  图片对象走 image，公式对象与 TeX 排版走 math；eikon 不解析 Markdown、不懂
  TeX，只提供承载、布局、占位与缺对象降级。
- **留在 chat**：消息/角色/耗时/用量、工具调用与结果配对、正式回答与中间叙述的
  区分、问题/选项、转录刷新与分组、默认折叠策略与摘要文本、面板 UI。聊天不再
  自己实现一套正文渲染。
- **思考/过程折叠框与流式显示**：
  - 思考、工具调用、工具结果等过程项按 chat 策略组成连续的**过程组**；过程组是
    eikon 文档里的可折叠块（内部内容是标准 eikon 块），从第一条过程项出现时就
    建立稳定 identity。
  - 折叠框用 eikon 的通用折叠机制与绘制；chat 只提供该过程组的 fold key、隐藏
    范围、摘要/状态与默认折叠策略，不另画折叠框。
  - 流式期间只做两件事：更新摘要/头部状态，向正文尾部追加节点。不重建过程组、
    不换 key、不在收尾时重新分组。这样用户展开/折叠的状态不会因流式结束而丢，
    框体不会跳动。
  - 折叠态：固定一行摘要（例如「思考中 · N 行 / M 字」+ 状态），正文不参与版面/
    绘制；摘要更新按刷新节拍节流，只重画摘要所在区域。展开态：正文随流式尾追加
    并跟底。
  - 如果需要“流动”的正文预览，只能是摘要行里的一行受限预览（宽度截断、固定行高、
    节流更新，由 chat 策略从正文尾部派生）；默认不做 ticker，也不让折叠框高度/
    位置随 token 变化。
  - 报错/打断/用户消息/中间叙述按 chat 策略打断或退出过程组：结束当前组，下一条
    过程项另起一个稳定组；不靠事后并串。当前「运行中每条各自成项、收尾再并串」
    的规则改成稳定组。
  - 折叠状态仍是 view state：按过程组/块的稳定 key 记在会话里，不写盘、不进
    undo；不同窗格各自独立。
- **依赖边界**：解析仍由 markdown 包提供；缺 markdown 时聊天正文退化为纯文本
  （标准块能力仍在 eikon，只是没有解析器产生它们）。缺 math/image 时公式/图片
  落占位。过程组、摘要、工具语义都在 chat；块、折叠协议、排版绘制都在 eikon。

### 2.9 边界与归属决定（审查后钉死）

#### 2.9.1 core 必载闭包

- core 必载 = `eikonal.editor` 及其闭包 + `eikonal.document` +
  `eikonal.typesetting` + `eikonal.typesetting.clim` + `eikonal.fold` +
  `eikonal.eikon`；`eikonal.eikon.generic` / `.book` 是 core 内按需样式系统，
  按 style 加载，不在最小必载闭包内。
- `eikonal.eikon` 依赖 `eikonal.api` / `eikonal.editor.api`，而 `eikonal.api`
  依赖 `eikonal.package`；因此包系统属 core 闭包的传递依赖。`run.lisp` 的 core
  断言从「core 不加载 package/api/eikon」改为「core 不加载
  math/image/sketch/markdown/chat.harness」；`EIKONAL_PACKAGES=0` 只关闭应用启动
  时的包自动加载，不关闭包系统和 core 内的 eikonal 文档栈。
- 内容子系统 = `eikonal.math`、`eikonal.image`、`eikonal.sketch`。core 必载入口
  不加载它们；应用入口默认加载，开关默认开（名称 UD3.1b 定，写进 run.sh/README）。
  headless 验收只装载上面列出的 core 必载系统闭包。
- 验收的系统闭包以本列表为准；§4 的「core 必载闭包」都指这一集合。

#### 2.9.2 eikonal.eikon 与可选子系统的所有权

- `eikonal.eikon` 系统源码（不含 `image/` 子树）不得有对 math/image/sketch 的编译期
  包限定引用，也不得 `typep` 它们的类。通用行内对象协议（kind、值形式/页面序列化、
  label/编号）归 eikonal 文档栈（协议放 `eikonal.document`，文档级编号/引用在
  `eikonal.eikon`）；math/image 分别注册 formula/image 对象的提供者；文档层的
  序列化、编号/引用只通过协议调用，不认具体类。
- 命令归子系统：公式插入/输入/结构/复制粘贴命令迁到 `eikonal.math`；图片、sketch、
  drawing 命令迁到 `eikonal.image` / `eikonal.sketch`；它们保留用户可见命令名和
  键位，不保留旧包里的符号别名。eikonal.eikon 只保留文档/块/编号/引用等不依赖
  具体对象类的命令；导出入口随 export/latex 加载。
- eikonal.eikon 的 `export-latex.lisp` 与 `eikon-export-book-latex` 迁到
  `eikonal.export/latex`；该命令在 export/latex 按需加载时注册，eikonal.eikon 不依赖
  export。`eikonal.export` / `eikonal.export/latex` 仍是按需系统，不进入 core 闭包。
- UD3.1a 负责上述协议与命令搬迁（含仍在同级 checkout 的 code/math/image/sketch
  源）；UD3.1b 才搬目录和清单。UD3.1a 完成后默认应用（含内容子系统）的公式/图片/
  sketch 行为不变；不加载它们时 eikonal 文档栈可加载、对象落占位。

#### 2.9.3 唯一文档类与 markdown

- 唯一文档类仍叫 `eikonal-document`，宿在 core 的 `eikonal.eikon`；`eikonal.document`
  保留协议/基类。markdown 的 ASDF 系统新增依赖 `eikonal.eikon`（core 内系统，不新增
  包清单 `:requires`）。
- `.md` 的 source 文本、source-mode 标记由 markdown 的 codec/mode 私有状态持有（挂
  在同一文档/mode 上）；文档类/格式选择按 format/mode 判断，不按 `typep` 判断
  `.eikon`。
- 删除 `markdown-document` 后，预览/行级装饰用临时 `eikonal.document:simple-document`
  实例（markdown 提供的投影函数生成，不落盘、不进文档模式）；不定义 markdown 专属
  文档类。

#### 2.9.4 清单、注册与生命周期

- `eikonal.eikon` / `eikonal.math` 不再是 runtime package：删除两者的
  `eikonal-package.sexp`，同时删除源码里的 `api:define-runtime-package "eikon"/"math"`
  与两者的 package lifecycle 注册；模式/文件类型/命令/钩子在系统加载时直接注册，
  不再有 package retire/卸载路径。`eikonal.image` / `eikonal.sketch` 不单独建清单。
- 包系统只剩 markdown/latex/pdf/ebib 四个 runtime package；`eikonal.image` 仍可作为
  pdf 等包的 ASDF 依赖按需装载。`dev/package-workspace.lisp` 的包名单、xref 数据、
  package 探针同步只保留这四个包名；`run.lisp` 的泄漏断言按 §2.9.1 更新。
- 默认应用只加载内容子系统完整列表；关闭内容子系统时 core 闭包仍可构建/启动，
  文档对象落占位；`run.sh` 用法/README 写明开关名与默认值。

#### 2.9.5 基础块与折叠

- 表格/代码的模型与纯操作、表格行列增删排序与单元格导航所需的纯函数、代码语言切换
  归 `eikonal.document`（GUI 与 `eikonal.eikon` 共用）；`eikonal.editor.surface`
  的命令只做 presentation/选区包装，
  两者同属 core 闭包（后者在 `eikonal.editor` 闭包内）。
- 折叠已有实现位于 `code/gui/clim-esa/base/block-fold.lisp`（`eikonal.editor.base`），
  `eikonal.fold` 只提供状态/分组。UD3.1c 把 `block-foldable-p` / 隐藏范围从
  heading/list-item 写死改为可折叠块适配器协议，并让现有两类经协议注册；过程组
  等适配器在 UD3.5 注册。折叠状态仍只进 view state。
- markdown 的表格/代码/标题/引用/列表插入与结构命令全部删除，统一走 eikonal
  通用命令；markdown 只保留 parser/writer/source 模式细节。若通用命令尚缺某种
  块操作，在 UD3.3 结果中列出遗留，不留第二套命令。

## 3. 切片

顺序：UD3.1a → UD3.1b → UD3.1c → UD3.2 → UD3.3 → UD3.4 → UD3.5。每片完成后再开
下一片；共享文件按 [README §1.1](README.md) 的窗口规则处理。UD3.1a 只改协议与
归属、不搬目录；UD3.1b 搬目录与装卸；UD3.1c 收口基础块/折叠/检查；UD3.5 依赖
UD3.1c 的通用折叠协议。

| 切片 | 目标 | 落点 | 判据 |
| :--- | :--- | :--- | :--- |
| **UD3.1a** 依赖与归属解耦 | 按 §2.9 定协议与归属：eikonal.eikon 去 math/image/sketch 编译期依赖，编号/标签走通用协议；公式命令迁 `eikonal.math`，图片/sketch 命令迁 `eikonal.image`/`eikonal.sketch`，`export-latex.lisp` 与 `eikon-export-book-latex` 迁 `eikonal.export/latex`；默认应用的公式/图片/sketch 行为保持，导出入口改按需 | 现 checkout（`code/eikon/`、`code/eikon/image/`、`code/math/`、`eikonal/code/export/`、协议/命令表的 core 侧） | 不加载 math/image/sketch 时 eikonal 文档栈能加载、`.eikon` 打开/保存可用（对象落占位）；加载内容子系统时公式/图片/sketch 的命令与行为不变；eikonal.eikon 系统源码无这三者的编译期包限定引用和类 `typep`；export 命令随 export/latex 加载；不保留旧包符号别名 |
| **UD3.1b** eikonal.eikon 源码入库 | `code/eikon/`（含 `image/` 的 sketch 源码）迁入 `code/eikon/`；`eikonal.eikon`、`.generic`、`.book`、`eikonal.image`、`eikonal.sketch` 系统名保留；eikonal.eikon 成为 core 必载（§2.9.1 闭包）；image/sketch 转为可选内容子系统（math 仍由包系统装载，UD3.2 入库）；取消 eikonal 安装清单与源码 runtime-package/lifecycle；`run.sh` 应用默认加载内容子系统（开关 UD3.1b 定名），core 泄漏断言/包名单/探针更新 | eikonal 仓（`code/eikon/`、`run.sh`、`run.lisp`、`dev/`、`Makefile`）+ 删除 eikonal.eikon checkout 的源码；重生成 `documentation/systems.md` | core 必载闭包（§2.9.1）可单独构建/启动，ASDF 闭包与源码无 math/image/sketch/markdown 编译期依赖；不加载内容子系统时 `.eikon` 打开/保存可用（对象落占位）；默认应用加载内容子系统后现有功能保持；可安装包清单剩 5 个（eikonal 已取消，math 到 UD3.2）；eikonal.eikon 无 `eikonal-package.sexp`，源码无 `define-runtime-package "eikon"` 与 lifecycle；模式/文件类型/命令/钩子按加载直接注册 |
| **UD3.1c** 基础块/折叠收口与检查迁移 | 表格/代码模型与纯操作归 `eikonal.document`，`eikonal.eikon` 的插入编排与 `eikonal.editor.surface` 命令共用；`table-*`/`code-*` 与 `eikon-insert-table`/`eikon-insert-code` 收成一套；块折叠由 heading/list-item 写死改为通用可折叠块适配器协议（现有两类经注册）；原 eikonal.eikon 检查按归属迁移（eikon 检查进 core，image/sketch 检查随可选子系统，依赖 math 的检查加载 math 后跑） | eikonal 仓（`code/document/`、`code/eikon/`、`code/gui/clim-esa/document-table-actions.lisp`、`document-structure-code.lisp`、`document-surface-table-navigation.lisp`、`code/gui/clim-esa/base/block-fold.lisp`、`dev/checks/`、测试入口） | 仅 core 必载闭包时 `.eikon` 的表格/代码块可插入、编辑、导航、保存（markdown 不加载），标题/列表项可折叠，折叠按 §2.9.5 适配器协议且状态只进 view state；原 eikonal.eikon 检查按归属跑通；core 闭包不因检查迁移加载可选子系统 |
| **UD3.2** math 入库 | `code/math/` 迁入 `code/math/`；`eikonal.math` + `.base`、TeX 引擎与全部包名保留；取消 math 安装清单与源码 runtime-package/lifecycle；作为可选内容子系统由应用默认加载；内容开关统一控制 math/image/sketch；公式对象协议不变 | eikonal 仓（`code/math/`、`run.sh`、`run.lisp`、`dev/`、`Makefile`）+ 删除 eikonal.math checkout 的源码；重生成 `documentation/systems.md` | math 检查从 core 侧可跑通；core 必载闭包不依赖 math；不加载 math 时 `.eikon` 里公式落占位并可写回；`eikonal.export/latex` 依赖在 core 仓内闭合（math/image/eikon 均为 core 仓系统），不再指向外部 checkout；应用内容开关统一控制 math/image/sketch；可安装包清单只剩 4 个；清单/源码注册口径同 UD3.1b |
| **UD3.3** markdown 统一模型 | markdown 解析成 `eikonal-document`（类留在 core `eikonal.eikon`，markdown 新增该 ASDF 依赖）；删除 `markdown-tree-document` / `markdown-document`；source 模式与源保真保留；结构命令改用 eikonal 树操作；删除 markdown 的表格/代码/标题/引用/列表插入与结构命令，统一走 eikon 通用命令；预览用临时 `simple-document` 投影，不定义 markdown 文档类；markdown 仍是包 | eikonal.markdown 仓（`tree.lisp`、`markdown-nodes.lisp`、`mode.lisp`、`packages.lisp`、`eikonal.markdown.asd`）+ 文档模型侧的接口调整（eikonal 仓） | `.md` source 模式字节保真、document 模式与 eikon 树往返；打开 `.md` 的文档类是 `eikonal-document`，格式/模式按 format/mode 判断，不用类 `typep`；不再存在第二套文档类定义；markdown 无表格/代码/标题/引用/列表专属结构命令；`.md` 里表格/代码块与 `.eikon` 走同一套模型和操作；预览不落盘、不进入文档模式 |
| **UD3.4** 收尾 | 六包→四包的文档/清单/探针口径统一；依赖方向与加载闭包按 §2.9.1 固化；旧包引用清理；README/COMPATIBILITY/开发文档与 run.sh 帮助同步 | 两仓的 `documentation/`、`dev/`、`COMPATIBILITY.md`、`README.md`、`Makefile` | 文档与清单一致；core 必载闭包（§2.9.1）的 ASDF 依赖/编译期引用无可选子系统引用；包探针只跑 4 个包；默认应用仍具备公式/图片/sketch；run.lisp 泄漏断言、package-workspace/xref 名单与四包口径一致；无旧包清单/安装迁移引用 |
| **UD3.5** 聊天转录统一到 eikon 投影 | 把现有 chat `message-node` 投影与 markdown provider 收口：聊天转录的 message/process 内容用 eikon 文档节点投影；正文标准块与折叠由 eikon 提供；过程组走 UD3.1c 通用可折叠块协议；流式期间稳定过程组、摘要节流更新、正文尾部追加；markdown 解析、math/image 对象按边界；聊天语义与面板 UI 留在 chat | eikonal 仓（`code/chat/`、`code/gui/clim-esa/chat/`、块折叠协议与文档模型）+ 相关测试 | 聊天正文没有 chat 专有的标准块转换/渲染；现有 message-node/折叠基线保留；思考/过程组流式期间 key 稳定、不换框；折叠态隐藏正文不重排，摘要只更新一次一行；展开/折叠状态跨流式结束保留；markdown/math/image 边界不变；过程组用通用折叠协议且无需改格式包 |

## 4. 验收

- core 必载闭包（§2.9.1 列出的系统）可以单独构建与启动；这些系统的 ASDF
  `depends-on` 闭包、这些 core 必载系统的源码中的编译期包限定引用不出现
  math/image/sketch/markdown；运行期可选接入只经注册/懒加载允许清单。`run.lisp`
  的泄漏断言按这个口径更新。
- 默认应用入口加载内容子系统后，公式、图片、sketch 与现在一样可用；关闭内容
  子系统时纯文本/富文本与 eikon 文档代码仍可用，对象落占位；开关默认开并在
  run.sh 用法/README 写明。
- `.eikon` 的格式、book、include、引用、surface 等既有检查从 core 侧全部通过。
- markdown source 模式字节保真、document 模式与 eikon 树往返；打开 `.md` 的文档类
  是 `eikonal-document`，格式/模式按 format/mode 判断；markdown 不定义第二套文档类，
  预览只用临时 `simple-document`。
- 表格/代码块只有一套能力：模型与纯操作在 `eikonal.document`，命令包装在
  `eikonal.editor.surface`（core 必载闭包内），版面在 eikonal/typesetting；不加载
  markdown/math/image/sketch 时仍能在 `.eikon` 中插入、编辑、导航、保存；markdown
  只负责语法解析与写回。标题/引用/列表也走同一套基础块命令，markdown 不保留
  专属插入/结构命令。
- 块折叠只有一套能力：折叠命令/标记/范围由 eikonal 文档栈提供，UD3.1c 起可折叠块
  经通用适配器协议注册；`.eikon` 与 `.md` 文档模式共用；折叠状态不写盘、不进
  undo，不同窗格独立；格式包不实现自己的折叠。
- 聊天正文是只读 eikon 文档投影：标准块、折叠、排版由 eikon 提供；图片走 image，
  公式走 math，解析走 markdown；chat 不另写正文渲染或标准块转换；现有
  message-node/chat 折叠基线保留。
- 思考/过程组流式期间 identity/fold key 稳定：不因 token 到来或回合收尾换框；
  折叠态只节流更新摘要、隐藏正文不重排；展开态正文尾追加；折叠状态跨流式结束保留；
  过程组使用 UD3.1c 通用折叠协议。
- 可安装包清单只剩 markdown / latex / pdf / ebib；`eikonal.eikon` 与
  `eikonal.math` 没有 `eikonal-package.sexp`，也没有源码里的
  `define-runtime-package "eikon"/"math"` 与 package lifecycle；
  `eikonal.image`/`eikonal.sketch` 不单独建清单；模式、文件类型、命令、钩子在系统
  加载时直接注册；包名单/探针/workspace/xref 只认四个包。
- `eikonal.export/latex` 的依赖在 core 仓内闭合，不再指向可安装包/外部 checkout。
- 原 eikonal.eikon 检查按归属迁移：eikon 检查从 core 侧跑通，image/sketch 检查随
  可选子系统，依赖 math 的检查在加载 math 后运行；core 闭包不因检查迁移加载可选
  子系统。
- 不留下历史兼容：无旧包清单、无旧安装目录迁移、无旧文档类别名、无 `.eik` 回归
  路径（现状已无，按回归保留）。

## 5. 明确不做

- 不把 TeX 引擎搬进 eikonal，不把数学间距/度量/符号表写进文档模型。
- 本轮不合并通用文本盒与 TeX 盒两套 IR；需要时另开任务。
- 不把折叠状态写进文档模型/文件，不为 markdown 或其他格式单独做一套折叠。
- 不为聊天另写一套正文渲染或过程折叠框；聊天不反向被 eikonal 文档模型依赖。
- 不为维持“core 不加载包系统”的旧口径而重构 `eikonal.api`/`eikonal.package`
  依赖；不为 code/eikon/math 保留 runtime package 声明或卸载路径。
- 不做沙箱、不做第三方生态、不恢复 `.eik`。
- 不保留「迁移期两套模型并存」或旧包形态的兼容路径。

## 6. 结果

### UD3.1a / UD3.1b（4b0abf15，eikonal.eikon 仓 3d92016）

- eikonal.eikon / eikonal.image / eikonal.sketch 源码迁入 `code/eikon/`；core 新增
  `document-object-label` / `document-object-reference-kind` /
  `document-object-caption` / `edit-document-object` 协议，eikon 索引/引用/命令改按
  协议分派，去掉对 math/image/sketch 类的 `typep`。公式命令、图片命令、figure 与
  sketch 集成、LaTeX 投影分别迁到 math/image 与 `eikonal.export/latex`。eikonal.eikon
  只依赖 core；`run.lisp` 把 eikonal.eikon 列入必载，内容子系统
  （generic/book/math/image）由 `EIKONAL_CONTENT` 控制。
- 验证：`make test` 383/0；`EIKONAL_RUN=0 ./run.sh` 通过；
  `EIKONAL_RUN=0 EIKONAL_CONTENT=0 ./run.sh` 通过并打印 `CORE-IS-LANGUAGE-NEUTRAL`；
  迁移后的 eikonal.eikon 18 个测试全过；只加载 eikonal.eikon 时 math/image/sketch
  包不存在。

### UD3.1c（3e6b9102）

- `code/document/block-operations.lisp` 收表格/代码纯操作；GUI 表格命令、结构命令与
  eikon 插入改调 `eikonal.document`。`block-fold.lisp` 改为通用适配器协议，
  heading/list-item 经注册；`EIKONAL_PACKAGES=0` 跳过启动自动加载。
- 验证：`make test` 383/0；`make test-fast` 536/0；手工表格插删行列、代码块、
  自定义折叠适配器冒烟通过。

### UD3.2（4ba86ec0、37172269；eikonal.math 仓 f972c8c）

- eikonal.math 源码与 TeX 引擎整体迁入 `code/math/`，取消 math 清单与
  runtime-package/lifecycle；旧同级 checkout 的 tracked 文件删除。内容开关统一控制
  math/image/sketch；`eikonal.export/latex` 在 core 仓内闭合。
- 顺带修复 `formula-editor-clear-cell` 重复定义导致的退格参数错误（37172269）。
- 验证：math 套件从 core 侧可运行；`check-commit-atomicity`、`check-token-property`
  在修复后通过。另更新了测试里依赖旧 core 内部符号的引用
  （`eikonal.editor.surface` / `eikonal.typesetting.clim`），并把
  `check-formula-inline` 的段缓存复用断言从「盒对象 EQ」改成「段落缓存值 EQ」
  （core 现在按设计复制盒几何，不再共享对象）。math 47 个脚本全部通过。

### UD3.3（eikonal.markdown 仓 6f9657a）

- markdown 删除 `markdown-tree-document` / `markdown-document` 两个类，文档统一为
  core `eikonal.eikon:eikon-document`；source 模式状态移到 markdown 侧弱表；
  预览返回临时 `simple-document`。删除 markdown 专属的标题/引用/列表/代码/表格
  结构命令与清单条目，表格操作统一走 core `table-*`。
- 验证：markdown 6 个测试脚本全部通过（check-eikon-convert 18、canonical 14、
  markdown 53、modes 13、table-edges 42、tree 67；合计 207 项）。
- **遗留**：旧 `com-markdown-tree-cycle-align` 列对齐循环随命令删除，core 暂无
  等价命令；按 §2.9.5 记录，不再留第二套实现，后续需要时在 core 补。

### UD3.4（收尾）

- 可安装包口径统一为四个：`eikonal.markdown`、`eikonal.latex`、`eikonal.pdf`、
  `eikonal.ebib`；eikonal.eikon / math / image / sketch 改注为 core 内系统。
  更新 README、COMPATIBILITY、MIGRATION、package-index、architecture、status、
  runbook、extension-protocol、image/eikon 文档、dev 检查/探针与打包脚本；
  `check-api-surface` 只扫描四个包目录；删除旧 `eikonal.eikon`/`eikonal.math`
  空 checkout；重生成 systems/manifest 文档。
- 验证：`make test` 383/0；`make test-fast`、headless 构建与
  `check-api-surface`（四个包）通过；`check-structure` 探针 24/0。
  `check-real-corpus` 已补加载 math/image（eikonal.eikon 不再自带内容），但当前
  knowledge 仓的页面仍是旧 `;;;` 页头，探针在 PF1.5 的 v1 preamble 检查处失败；
  这是语料未迁移，不是 UD3 回归。

### UD3.5（526df1de、e565271d、eikonal.markdown 9c712ac）

- 已把 chat 的标准块转换与代码着色移出 chat：markdown 提供
  `markdown-block-document-nodes` / `markdown-blocks-document-nodes`（code/table 升级
  为块节点、:compact、围栏行合并），lisp-mode 提供 `colorize-code-block-node`；
  chat 只消费 provider。进程分组改为运行中也并串，并用
  `chat-process-group-key` 固定第一条消息的稳定 key（单条过程消息也包成组），
  跨流式结束保留折叠状态；`chat-message-default-fold-p` 不再在 running 时返回 NIL。
- 过程组现在是 eikonal 文档里的顶层可折叠块 `:chat-process-group`：块内是摘要/抬头
  节点，成员节点作为后续顶层块携带 `:chat-group-id`；chat 注册 UD3.1c 通用
  `block-fold-adapter`，隐藏范围按组 id 计算，块折叠状态存每个编辑器 session 的
  view-state。默认折叠策略按组首次出现时写入（再看用户展开/收起），同一组的稳定
  key 贯穿追加、工具结果合并和回合收尾。Tab/折叠命令和 `C-x t` 走通用
  block-fold；摘要/间距从该状态读取。live reasoning 仍是独立实时块（原基线），
  其折叠键仍是固定的 `:live-reasoning`。
- 已跑：core `make test` 383/0；eikonal.chat store 测试 34 项通过；
  `check-chat-process-group-block` 探针 6/6；离屏 frame 的过程组 toggle 探针
  （`before=T → after-first=NIL → after-second=T`）；折叠态与
  展开态的版面行数为 5 / 11（成员确实不进版面）；2000 条消息投影探针 6/6；
  手工分组探针验证运行中追加与收尾后 key 相同、代码块经 markdown 转换并按
  lisp-mode 着色。UD3.5 验收已收口。
