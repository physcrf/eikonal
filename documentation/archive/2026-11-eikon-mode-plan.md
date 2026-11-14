# eikon 模式（`.eikon` 全量文档）规划

> **状态：current（implemented 2026-10-27，P2.6）**；2026-11-06 对齐 UD1 树文档；2026-11-04 复核清单版本、
> file-types、写盘形式与 surface 键位。`eikonal.eikon` 是九个可安装包
> 之一；
> `.eikon` / `eikon-mode` / 页面 v3 / 嵌入文档引用已落地，旧 `.eik` 是只读 legacy。
> 拆包历史见 [archive 压缩包](archive/2026-11-archive-docs.tar.gz)；当前任务见
> [tasks/README.md](tasks/README.md)。

> 范围：新增 `eikonal.eikon` 包、`.eikon` 后缀、全量 document 模式与文件格式。
> 本文是该模式的实现说明；拆包顺序、富文本、包迁移与缺包占位见
> [archive 压缩包](archive/2026-11-archive-docs.tar.gz)，
> 文档模型见 [document-model.md](document-model.md)，
> 对象见 [image.md](image.md)、[link-system.md](link-system.md)。

## 0. 一句话

`.eikon` 是 eikonal 自己的全量文档：**一棵 document tree 是内容真相**，写成可运行的
Lisp 页面；可以放富文本、公式、图片、链接、嵌入文档和块。模式、格式与命令由普通包
`eikonal.eikon` 提供，核心只保留 document/session/page codec 框架与文件格式注册表。

> 2026-11-05（2026-11-06 对齐）：`.eikon` 不是另一套 document 模型。它和 `.md` 是**同一套
> document 模型**（各自一棵树），页面格式只是 codec；差异在 mode / capabilities / view。
> `.md` 也已默认树文档（UD1 Stage 4），见 [UD1](archive/2026-11-UD1-unified-document.md)。

## 1. 现状（P2.6 迁移前基线）

- P2.6 前 `.eik` 的 tree backend 在 `code/base/eik-document.lisp`（已搬走）：
  `eik-document`（`simple-document` 子类）、页面元素 ↔ 节点 codec、原子保存、
  只读 header、`eik-mode`；
- `.eik` 的文件分派硬编码在 `code/gui/clim-esa/files.lisp`、
  `main-surface.lisp`、`document-editor.lisp`、`windows.lisp`、`gui.lisp`；
- `.eik` 页面已经是 document tree：文本、`:line`、行内对象、v2 块页面；
- 对象来自 math/image/link/rich-text 包；缺包时已有 `foreign-object` 占位方案；
- `.eikon` 仓库 `../eikonal.eikon/` 已实现：`eikonal.eikon.asd` / `packages.lisp` /
  `node.lisp` / `eikonal-document.lisp` / `eikonal-mode.lisp` / `commands.lisp` /
  `tests/`。

## 2. 目标与非目标

### 2.1 目标

- `.eikon` 后缀与 `eikon-mode`，作为 eikonal 的默认全量文档格式；
- 文本、富文本属性、公式、图片、链接、嵌入文档、块（标题/列表/引用/代码/表格）；
- 所有带属性的显示走核心 `eikonal.rich-text`；
- 对象编辑/插入/打开有统一命令；缺对象包时用占位对象，不改数据；
- 打开、编辑、保存、撤销、只读、line view 回退都完整；
- 模式/格式/命令由 `eikonal.eikon` 包提供，可安装/加载/卸载；
- 旧 `.eik` 文件可读（至少只读）；新文件写 `.eikon`。

### 2.2 非目标

- 不做 Markdown/LaTeX 的替代品；不解析 HTML；
- 不做 PDF/视频/音频对象（PDF 归 `eikonal.pdf`）；
- 不做协同编辑、远程文档、数据库存储；
- 不做嵌入文档的自动同步/冲突合并（第一版是只读引用或显式刷新）；
- 不做任意 Lisp 沙箱：`.eikon` 仍和 `.eik` 一样是**可执行页面**，信任模型不变；
- 不做逐字节源码 round-trip（对象形式与未编辑区域按现有 document 序列化）。

## 3. 数据模型与格式

### 3.1 内容真相

- `eikon-document` 持有节点序列、注解、路径、只读标志、落盘页面快照；
- 节点/块使用与 `.md` 目标同一套 document 协议，不是 eikon 私有的树；
- 文本是 `text-run`，换行 `line-break`，对象 `inline-object`，块 `block`；
- 节点属性仍是不解释的数据；样式由 rich-text 绘制；
- 撤销/事务走 document session；buffer 行存储不参与 `.eikon` 正文。

### 3.2 页面格式 v3

新文件头：

```lisp
;;; eikonal-version: 3
;;; eikonal 文档（.eikon）：一个页面。
(eikonal.base:document
  "text"
  :line
  (eikonal.math:make-math-formula ...)
  (eikonal.image:make-image ...)
  (eikonal.link:make-link ...)
  (eikonal.eikon:make-embedded-document :path "chapter.eikon")
  (eikonal.base:make-block-page :heading (list "Title") :attributes (:level 1)))
```

- 读：`read` + `eval` 页面 → 元素 → 节点；缺包构造落 `foreign-object`；
- 写：节点 → 页面元素 → 可运行形式；对象用 `make-load-form`；
- v1/v2 页面照读；v3 只新增对象/头部语义，不破坏旧元素；
- 只读 header 继续支持；
- 文件扩展名 `.eikon`；旧 `.eik` 走 legacy 读取。

### 3.3 嵌入文档

`embedded-document-object`：

- 字段：`path`（相对/绝对）、`read-only-p`、`title`（没有 page 快照槽）；
- 第一版按**引用**：显示文件名/标题与只读预览，`C-c C-o` 在独立 surface 打开；
- 打开时按 `.eikon` 规则解析；目标缺失/缺包 → 占位框 + 原因；
- 保存只写引用（不内联整页）；`M-x eikon-import-document` 才把内容铺平插入；
- `make-load-form` 写 `(eikonal.eikon:make-embedded-document :path ... :title ...)`；
- 没有 eikon 包时的占位来源已有通用 `foreign-object`，不需要新类型。

### 3.4 文件身份

- 原子写：临时文件 + rename，失败回滚；
- 保存后更新路径与落盘快照；
- 修改判定仍比较页面形式；
- 只读 header / chmod 只读 / 包缺失时的只读策略分开。

## 4. 模式与命令

### 4.1 能力

`eikon-mode` 声明：

```text
:text.edit :text.markup :selection :copy
:inline.link :inline.image :inline.object :object.edit
:block.heading :block.list :block.quote :block.code :block.table :block.edit
```

所有操作走 `session-edit`；对象编辑走 document 事务；不允许的操作在开事务前拒绝。

### 4.2 建议键位

| 键 | 命令 |
| --- | --- |
| `C-c C-m` | 插入/编辑公式（math） |
| `C-c C-l` | 插入/编辑链接（link） |
| `C-c C-i` | 插入图片 / 编辑 alt（image） |
| `C-c C-d` | 插入嵌入文档 |
| `C-c C-o` | 打开光标处链接/对象/嵌入文档 |
| `C-c C-e` | 编辑当前对象（公式结构/图片属性/链接） |
| `M-↑/M-↓` | 块/对象上下移动 |
| `C-c C-t` | 表格：插入/切换单元格 |
| `C-c C-r` | 回到 line view（只读源码；surface 表里绑的是 `return-main-surface`） |
| `C-x C-s` | 保存 `.eikon` |
| `C-x C-v` | 在 line view 与 surface 之间双向切换（`toggle-main-document-surface`） |

键位在包里定义，核心 `global-table` 只保留通用编辑键；包加载/卸载时绑定/清理。
注意 `C-c C-i` / `C-c C-d` 与 image 包的 `edit-image-alt-at-point` / `reload-image` 同绑在
`global-table` 上：同时装两个包时后加载者覆盖前者（eikon 模式里以 eikon 的命令为准）。

### 4.3 块与行内标记

- 标题：设置/升降级；
- 列表：无序/有序/任务；
- 引用、代码围栏、表格：包裹/切换；
- 行内：粗体/斜体/代码/删除线；属性走 rich-text；
- 所有结构命令只改当前节点/源码 span，不重建整篇。

### 4.4 对象命令

- 公式：插入表达式、点入子式、结构命令、直接键入；走 math 包；
- 图片：插入路径/字节、alt、reload、缺图占位；走 image 包；
- 链接：插入/编辑 label+URL、打开；走 link 包；
- 嵌入文档：插入引用、打开、刷新、导入铺平；由 eikon 包自己实现。

## 5. 包与核心边界

### 5.1 `eikonal.eikon` 包

- 包名 `eikon`；系统 `eikonal.eikon`；入口系统 `eikonal.eikon`；
- 清单：

```lisp
(:name "eikon"
 :version "0.4.1"
 :api-version 13
 :kind :runtime
 :summary "eikonal 全量文档模式（.eikon）"
 :systems ("eikonal.eikon")
 :entry-system "eikonal.eikon"
 :requires (("link" ">=0.1") ("math" ">=0.1") ("image" ">=0.1"))
 :provides (:modes ("eikon-mode")
            :file-types ("eikon" "eik"))
 :commands (...))
```

- 全量模式默认硬依赖 link/math/image，保证公式/图片/链接开箱可用；
- 若以后要做“最小 eikon”，再拆成 soft deps + 推荐包集；
- 缺这些包时 eikon 包不加载，但 `.eikon` 文件仍可由核心通用占位/只读路径打开。

### 5.2 核心保留

- document 协议、simple-document、transaction、session、layout、surface；
- 页面 codec 的基础函数（`load-document` / `document-form` / `write-document-to-stream`）；
- 文件格式注册表：后缀 → reader/writer/opener/session factory；
- 通用 tree session 与主编辑区切换，不引用 `eikon-document` 类；
- `open-link` 分派、object kind 词汇、`foreign-object`；
- rich-text 核心系统。

### 5.3 从核心移走

- `code/base/eik-document.lisp` 的 `eik-document` / `eik-mode`；
- `files.lisp` / `main-surface.lisp` / `document-editor.lisp` / `windows.lisp` /
  `gui.lisp` 里对 `.eik` 与 `eik-document` 的硬编码；
- `eikonal.api` 的 `eik-mode` / `eik-document` 导出（v5 移除或改名）；
- `.eik` 文件类型注册；改为包注册 `.eikon`，旧 `.eik` 作为 legacy。

### 5.4 需要的核心扩展

- `register-document-format` / `document-format-for-path` / `document-format-for-type`：
  - 键是后缀；值是 reader/writer/opener 或 hook；
  - `open-path`、`read-path-into-buffer`、保存按后缀分派；
  - 无注册后缀仍走纯文本。
- 主编辑区的“当前 tree document”从 eik 专用槽改成通用 `document-session` 槽；
- 保存命令走 `session-save` / 文档保存协议，不再 `typep eik-document`；
- 只读源码 line view 由包提供 `serialize-source`；
- 这些入口放 API v5，包不直接引用 `eikonal.editor.base::`。

## 6. `.eik` → `.eikon` 迁移

- 新文件只写 `.eikon`；`define-file-type ("eikon")`；
- 旧 `.eik`：
  - 第一版保留只读 legacy reader（同一页面 codec，打开后提示“旧格式，另存为 .eikon”）；
  - 或者完全拒绝，并在 MIGRATION 里给重命名命令；
  - 推荐保留一个版本的只读兼容，避免用户资料打不开；
- 文档/测试/fixture 全部改后缀；
- `M-x eikon-save-as`：把当前 `.eik` 另存为 `.eikon`（没有 `eikon-rename-file` 这个名字）；
- 格式版本 2 → 3：只有新对象/嵌入文档需要；旧页面读入后保存即升 v3。

## 6b. 落地情况（2026-10-27）

- **核心**：`code/base/tree-document.lisp` 提供 `TREE-DOCUMENT` 基类与
  `REGISTER-DOCUMENT-FORMAT` 注册表；`.eikon` / `.eik` 由 eikon 包注册，核心不再引用
  `eik-document` / `eik-mode`，也不再硬编码后缀。`check-structure` 断言核心不加载
  `eikonal.eikon` 且没有具体文档格式。
- **eikon 包**：页面 v3 头 `;;; eikonal-version: 3`；v1/v2 照读；`make-load-form`
  写公式/图片/链接/嵌入文档；缺包形式仍走 `foreign-object` 并逐字写回。
- **文件分派**：`.eikon` 默认；`.eik` 只读 legacy，打开时提示另存，不静默改名。
  `M-x eikon-save-as` 是推荐迁移入口。
- **命令**：`C-c C-m` 公式、`C-c C-l` 链接、`C-c C-i` 图片、`C-c C-d` 文档引用、
  `C-c C-o` 打开、`C-c C-e` 编辑对象、`C-c C-t` 表格、`C-c C-h/j/q/k` 标题/列表/
  引用/代码。
- **嵌入文档**：第一版按引用保存 path/title，只读预览；`M-x eikon-import-document`
  才铺平插入。
- **测试**：eikon 仓 `check-eikon-format` / `check-eikon-mode` /
  `check-eikon-surface`；核心 `check-file-io` / `check-main-surface` /
  `check-foreign-objects` 改走 `.eikon` 与通用格式注册。

## 7. 阶段

| 阶段 | 内容 | 估计 | 退出条件 |
| --- | --- | --- | --- |
| E0 | 规划、基线、旧 `.eik` 清点 | 0.5 | 文档/测试清单 |
| E1 | 核心文件格式注册表 + 通用 session 槽 | 2–3 | 无 eik 硬编码；纯文本仍通 |
| E2 | `eikonal.eikon` 包骨架、mode、页面 codec | 2–3 | 打开/保存/只读/撤销 |
| E3 | 对象与命令（rich-text/math/image/link/嵌入） | 3–4 | 插入/编辑/往返 |
| E4 | `.eik` legacy 与后缀迁移 | 1 | 旧文件可读/另存 |
| E5 | surface/line view/主编辑区回归 | 1–2 | 真实窗口截图 |
| E6 | 测试、文档、发布 | 1 | 审计全绿 |

合计约 **10–15 轮**，包含在 `package-split-plan` 的 P2.6。

## 8. 验收

- 打开 `.eikon` → 编辑文本/富文本/块/对象 → 保存 → 重开，内容一致；
- 公式、图片、链接、嵌入文档都能插入、编辑、撤销、保存；
- 缺少 math/image/link 包时，对象至少以占位显示，保存不丢；
- 只读 header、chmod 只读、缺文件图片/嵌入文档都有可读提示；
- line view 只读源码可回 surface；
- 包卸载后模式/文件类型/命令清理；已打开 session 不崩；
- `.eik` legacy 文件可读，另存 `.eikon` 成功；
- 核心不引用 `eikon-document` 类；文件分派无 `.eik` 硬编码；
- `make check` / `make audit` / `make workspace` / `make packages` 全绿。

### 审计建议

- `check-eikon-mode`：能力、命令、session-edit、撤销、只读；
- `check-eikon-format`：v1/v2/v3 页面、对象、块、嵌入文档、坏文件；
- `check-eikon-surface`：主编辑区打开/保存/line view/session 迁移；
- `check-eikon-package`：install/load/unload、文件类型注册/清理；
- `check-foreign-objects`：缺 math/image/link 的占位与逐字保存。

## 9. 风险

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| 核心 `.eik` 硬编码面大 | 抽包牵动 files/main-surface/gui/windows | E1 先做注册表/通用槽，再搬 E2 |
| API v5 改动 | 包与核心反复改 | 先定 reader/writer/opener/session 四个面 |
| 格式 v3 兼容 | 旧页面打不开 | v1/v2 读、v3 写；fixture 覆盖 |
| 嵌入文档递归/缺失 | 打开循环、占位不清 | 只读引用、深度限制、明确错误 |
| 硬依赖 math/image/link | 最小安装变重 | 第一版接受；后续可拆 soft deps |
| 逐字保存承诺 | 与 document 序列化冲突 | 只承诺对象/未编辑区域语义，不承诺整文件字节 |
| 对象命令与包命令重复 | 键位冲突 | eikon 只做文档级命令，对象编辑委托包 |

## 10. 待定

1. **硬依赖还是 soft deps**：本文默认 eikon 硬依赖 link/math/image；若要做最小
   eikon，改成 soft deps + 推荐包集。
2. **旧 `.eik`**：只读兼容保留多久？建议至少一个发布周期。
3. **嵌入文档**：只读引用 vs 内联快照；建议先引用，内联后续。
4. **格式版本**：v3 是否现在启用，还是 v2 继续用、只换后缀？建议 v3 标记新语义。
5. **模式名**：`eikon-mode`；是否保留 `eik-mode` 别名？建议不保留，文档统一。

## 11. 相关文档

- [拆分/迁移（归档包）](archive/2026-11-archive-docs.tar.gz)：拆包顺序、rich-text 入核、P2.6
- [document-model.md](document-model.md)：节点/事务/annotation
- [rich-text.md](rich-text.md)：属性与绘制
- [image.md](image.md)、[link-system.md](link-system.md)：对象
- [status.md](status.md)：当前能力与缺口
