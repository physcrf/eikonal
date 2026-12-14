# UD3 eikon 文档模型统一

> 状态：**design（2026-12-14，未开工）**。用户 2026-12-14 口径：**不考虑历史兼容**。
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
- 六个可安装包里，eikon 是完整文档模式的归属，math 已经只是对象提供者
  （清单无 mode/file-type，[eikonal.math.asd](../../../eikonal.math/eikonal.math.asd)），
  但它的 TeX 引擎与文档模型的所有权关系没有在仓库/系统层面定下来。
- 表格和代码块现在被拆成两套：core 已有通用 `:table` / `:table-row` /
  `:table-cell` / `:code` 块与 `table-*` / `code-*` 命令，markdown 包却又定义
  `markdown-tree-insert-table-row` / `markdown-tree-insert-code-block` 等一套；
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
  **TeX 数学引擎留在 math**（[typesetting/README.md](../../../eikonal.math/typesetting/README.md)），
  公式通过 `inline-object-typeset-box` 协议接入通用排版。
- **不另立第二份真相**：文档内容只在 eikon 文档树里；mode/codec 私有状态
  （例如 `.md` 的 source 文本）挂在同一文档/mode 上，不复制节点、事务、序列化语义。

### 2.2 基础块能力（表格、代码块、折叠等）归 eikon

标题、列表、引用、**代码块、表格（table/row/cell）** 是文档模型的基础块词汇，
不是某个格式包的能力：

- **模型**：这些块的 kind、属性与不变量（表格的行/列/单元格、代码块语言、
  `:edited` 等）属于 `eikonal.document` / `eikonal.eikon`；表格的插入/删除行列/
  排序、单元格导航、代码块插入与语言切换是 eikon 通用操作与命令。
- **收口**：core 现有的 `table-*` / `code-*` 与 eikonal.eikon 的
  `eikon-insert-table` / `eikon-insert-code` 收成一套，不再有 markdown 专属的
  表格/代码结构命令；标 `:edited`、保留/重建原始源码是 codec 的写回细节，留在
  markdown 等格式包。
- **版面**：表格布局/绘制、代码块的框与语言区是通用排版/绘制能力（core 的
  `eikonal.typesetting*` / eikon 文档栈），不依赖 markdown、math、image、sketch。
- **可用性**：只加载 core 必载闭包 + eikonal 文档栈时，就能在 `.eikon` 里插入、
  编辑、导航、保存表格和代码块；markdown 等包只负责把这些块解析/写回自己的
  文件语法。
- **折叠**：块折叠是 eikonal 文档栈的基础能力，不是 markdown / chat 的专利。
  可折叠块集合、隐藏范围、折叠命令与折叠标记由 core 的通用块折叠（`eikonal.fold`
  + `base/block-fold.lisp` + surface 命令）提供，所有树文档共用；markdown 等格式包
  不自己实现折叠。当前可折叠的是 heading / list-item，若以后扩到 code/table/quote，
  按 eikonal 块的描述（kind/属性）定义，不按文件格式分支。
- **折叠状态不是文档内容**：折叠属于会话的 view state，key 用 `:block-id` 或块对象；
  同一文档的不同窗格可以各折各的；不写进 `.eikon` / `.md`，不进 undo、不进序列化。
  `eikonal.fold` 保持纯 CL、无 document / CLIM 依赖的通用机制。

### 2.3 系统归位（最终形态）

| 系统 | 归属 | 加载 | 职责与约束 |
| :--- | :--- | :--- | :--- |
| `eikonal.document` | core 必载 | 是 | 节点、位置、区间、注解、事务、undo；不依赖 CLIM/排版 |
| `eikonal.typesetting` + `.typesetting.clim` | core 必载 | 是 | 通用盒模型、断行、布局、查询、编号几何；只依赖文档协议 |
| `eikonal.eikon` | core 必载 | 是 | 唯一文档模型、`.eikon` codec、基础块（标题/列表/引用/代码块/表格）与通用结构操作、编号/引用/文档级策略；不引用 math/image/sketch |
| `eikonal.fold` + 文档块折叠（base/surface） | core 通用机制 | 是 | 展开状态、相邻分组、隐藏范围、折叠命令与标记；只认 eikonal 块、不认格式；状态是 view state，不进文档/序列化 |
| `eikonal.eikon.generic` / `.book` | core | 样式系统 | generic/book 样式与生成块；依赖 `eikonal.eikon` |
| `eikonal.math` + `.base` | core 仓内可选子系统 | 应用默认开、core 必载闭包不加载 | 公式/数学环境对象、TeX 引擎、符号/度量、LaTeX/MathML 导入导出、结构编辑；系统名与包名保留 |
| `eikonal.image` / `eikonal.sketch` | core 仓内可选子系统 | 同上 | 图片对象/provider、sketch 动画；随 eikonal.eikon 的合并一起入库 |
| `eikonal.export` / `.export/latex` | core 按需系统 | 按需 | 可依赖 eikon 模型与内容子系统，但不得被 core 必载系统依赖 |
| markdown / latex / pdf / ebib | 同级 checkout、可安装包（4 个） | 包系统 | 只依赖 eikonal 文档模型/公共 API；markdown 解析成 eikon 文档，保留自己的 codec 与 source 模式 |

依赖方向只有一个：`eikonal.document` → 通用排版/渲染协议 → `eikonal.eikon` →
内容子系统与外部包。**core 必载闭包不得出现 math/image/sketch 的符号引用或系统依赖。**

### 2.4 加载与分发

- 可安装包从 **6 个** 变 **4 个**（markdown / latex / pdf / ebib）；
  `eikonal.eikon` 与 `eikonal.math` 的安装清单取消，系统与 Lisp 包名保留为最终名。
- eikonal 仓内的 eikonal.eikon / image / sketch / math 是**内容子系统**，不再是包：
  应用入口（`run.sh`）默认加载内容子系统的完整列表；core 必载入口不加载它们。
  需要最小镜像时提供应用层显式开关（开窗时命名，默认开），headless 验收直接装载
  core 必载闭包。
- `eikonal.eikon/`、`eikonal.math/` 源码迁入 `eikonal/code/eikon/`、
  `eikonal/code/math/`；迁移用「目标先加、源后删、pin 同步」的顺序。旧 checkout
  迁完后不再参与构建；同级 checkout 只剩四个包。
- 剩余四个包的清单、版本、依赖照旧；它们需要的 API 变化直接改，不保留旧别名。

### 2.5 排版边界

- eikonal 文档栈拥有通用排版内核 `eikonal.typesetting`（盒/glue、固定度量协议、
  断行、行/页布局、content-line/query、编号几何）。
- math 继续拥有 TeX 数学排版：`mlist_to_hlist`、noad、间距/风格、定界符增长、
  CM 度量、符号表。**不把 TeX 引擎搬进 eikonal。**
- 本轮**不合并**通用文本盒与 TeX 盒两套 IR；公式仍由 math 生成 TeX 盒，经行内对象
  协议转成文档排版盒。将来若要抽通用盒原语另开任务。

### 2.6 markdown 统一

- markdown 的解析产物直接是 eikon 文档；删除 `markdown-tree-document` /
  `markdown-document` 两套类及其重复的树事务/序列化代码。
- `.md` 的 source 模式保留（文本即真相、源保真回写，G6）；document 模式以
  eikon 树为真相。两种模式共用 eikon 的节点/事务/查询，markdown 只保留自己的
  parser、writer、mode 命令和 source 状态。
- markdown 仍是可安装包，不是内容子系统；它依赖 eikonal 的文档模型，不反向被
  core 引用。
- 删除 markdown 自己的表格/代码结构命令（`markdown-tree-insert-table-row`、
  `markdown-tree-insert-code-block` 等），统一走 eikon 通用命令；markdown 只保留
  这两种块的解析、写回与 source 模式细节。
- markdown 不定义自己的折叠；表格、代码块等块在文档模式下的折叠与 `.eikon`
  走同一套 core 块折叠。

### 2.7 明确不留历史兼容

- 不保留 `eikonal.eikon` / `eikonal.math` 的可安装包形态、安装目录迁移、
  selected 条目迁移、旧版本约束或旧 API 别名。
- 不保留 `.eik` 回归路径，不保留 `markdown-tree-document` 兼容层，不保留第二套
  文档类做迁移桥。
- 上表的系统名/包名就是最终名；迁移期间不新增「旧名 → 新名」的 shim。
- 用户目录里旧的 `eikonal.eikon-*` / `eikonal.math-*` 安装目录不迁移，直接清掉。

## 3. 切片

顺序：UD3.1 → UD3.2 → UD3.3 → UD3.4。每片完成后再开下一片；共享文件按
[README §1.1](README.md) 的窗口规则处理。

| 切片 | 目标 | 落点 | 判据 |
| :--- | :--- | :--- | :--- |
| **UD3.1** eikonal.eikon 入库 | `eikonal.eikon/` 迁入 `code/eikon/`；`eikonal.eikon`、`.generic`、`.book`、`eikonal.image`、`eikonal.sketch` 系统名保留；eikonal 文档栈成为 core 必载；**表格/代码块的模型、通用操作与版面归 eikonal（`table-*` / `code-*` 与 `eikon-insert-table` / `eikon-insert-code` 收口）**；**块折叠作为 eikonal 文档栈通用能力（标题/列表项，view state，不序列化）**；image/sketch 转为可选子系统；取消 eikonal 安装清单；`run.sh` 默认加载内容子系统；core `export/latex` 不再跨包依赖；原 eikonal.eikon 检查迁进 core | eikonal 仓（`code/eikon/`、`code/export/`、`code/gui/clim-esa/document-table-actions.lisp`、`document-structure-code.lisp`、`block-fold.lisp`、`run.sh`、`Makefile`、`dev/`）+ 删除 eikonal.eikon checkout 的源码 | 不加载 math/image/sketch 时 eikonal 文档栈能加载、`.eikon` 打开/保存可用（对象落占位）；**仅 core + eikonal 时表格/代码块可插入、编辑、导航、保存，标题/列表项可折叠**；原 eikonal.eikon 检查通过；core 必载闭包不依赖可选子系统 |
| **UD3.2** math 入库 | `eikonal.math/` 迁入 `code/math/`；`eikonal.math` + `.base`、TeX 引擎与全部包名保留；取消 math 安装清单；作为可选内容子系统由应用默认加载；公式对象协议不变 | eikonal 仓（`code/math/`、`run.sh`、`dev/`）+ 删除 eikonal.math checkout 的源码 | math 检查从 core 侧可跑通；core 必载闭包不依赖 math；不加载 math 时 `.eikon` 里公式落占位并可写回 |
| **UD3.3** markdown 统一模型 | markdown 解析成 `eikonal-document`；删除 `markdown-tree-document` / `markdown-document`；source 模式与源保真保留；结构命令改用 eikonal 树操作；**删除 markdown 的表格/代码结构命令，统一走 eikon 通用命令**；markdown 仍是包 | eikonal.markdown 仓 + 文档模型侧的接口调整（eikonal 仓） | `.md` source 模式保真、document 模式与 eikon 树往返；打开 `.md` 的文档类就是 eikon 文档；不再存在第二套文档类定义；`.md` 里表格/代码块与 `.eikon` 走同一套模型和操作 |
| **UD3.4** 收尾 | 六包→四包的文档/清单/探针口径统一；依赖方向与加载闭包固化；旧包引用清理 | 两仓的 `documentation/`、`dev/`、`COMPATIBILITY.md`、`README.md`、`Makefile` | 文档与清单一致；core 必载闭包无可选子系统引用；包探针只跑 4 个包；默认应用仍具备公式/图片/sketch |

## 4. 验收

- core 必载闭包可以单独构建与启动；`grep` / 系统依赖中不出现 math/image/sketch
  的符号或系统名。
- 默认应用入口加载内容子系统后，公式、图片、sketch 与现在一样可用；关闭内容
  子系统时纯文本/富文本与 eikon 文档代码仍可用，对象落占位。
- `.eikon` 的格式、book、include、引用、surface 等既有检查从 core 侧全部通过。
- markdown source 模式字节保真、document 模式与 eikon 树往返；markdown 不定义
  第二套文档类。
- 表格/代码块只有一套能力：模型、操作、命令、版面都在 core/eikonal；不加载
  markdown/math/image/sketch 时仍能在 `.eikon` 中插入、编辑、导航、保存；markdown
  只负责语法解析与写回。
- 块折叠只有一套能力：折叠命令/标记/范围由 eikonal 文档栈统一提供，`.eikon` 与
  `.md` 文档模式共用；折叠状态不写盘、不进 undo，不同窗格独立；格式包不实现
  自己的折叠。
- 可安装包清单只剩 markdown / latex / pdf / ebib；`eikonal.eikon` 与
  `eikonal.math` 没有 `eikonal-package.sexp`。
- `eikonal.export/latex` 的依赖在 core 仓内闭合，不再指向可安装包/外部 checkout。
- 不留下历史兼容：无旧包清单、无旧安装目录迁移、无 `.eik` 路径、无旧文档类别名。

## 5. 明确不做

- 不把 TeX 引擎搬进 eikonal，不把数学间距/度量/符号表写进文档模型。
- 本轮不合并通用文本盒与 TeX 盒两套 IR；需要时另开任务。
- 不把折叠状态写进文档模型/文件，不为 markdown 或其他格式单独做一套折叠。
- 不做沙箱、不做第三方生态、不恢复 `.eik`。
- 不保留「迁移期两套模型并存」或旧包形态的兼容路径。

## 6. 结果

（未开工。每个切片完成后在此记录改了哪些文件、跑过哪些检查、验收数字与遗留。）
