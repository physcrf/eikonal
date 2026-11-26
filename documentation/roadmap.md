# document-first 目标骨架与不变量（编辑面）

> 状态：**已清空（2026-11-26）**：UD1 Stage 0–5 完成、统一模型已落地；没有未完成的
> 路线图项。本文保留目标骨架、不变量与数据真相分配。
> 
> 定位：本文是工作台的**编辑面骨架**（L0/L2）；工作台分层与阶段见
> [platform-roadmap.md](platform-roadmap.md)（原平台路线，2026-11-07 降级），总纲见
> [architecture.md §1.0](architecture.md)。
> 
> 2026-10-28 压缩：删除已完成的 A–G 阶段、接口草图、验收表与 2026-10-26 的现状核对，
> 只保留不随时间变的目标、骨架、不变量、数据真相分配与 mode 能力模型。迁移期执行计划
> （归档）见 [archive/2026-10-document-migration.md](archive/2026-10-document-migration.md)，
> 任务与并行窗口见 [tasks/README.md](tasks/README.md)，旧版在 git 历史里。
> 
> 相关：[architecture.md](architecture.md)、[document-model.md](document-model.md)、
> [mode-system.md](mode-system.md)、[rich-text.md](rich-text.md)；
> 统一模型与可编辑块的阶段见 [UD1](archive/2026-11-UD1-unified-document.md)。

## 0. 一句话

**Document 是编辑面，mode 是能力层，存储实现（text-buffer / tree document）只是后端。**

- 面板（主编辑区、帮助、聊天、包列表、document 窗口）都显示一个 document；
- mode 决定这个 document 允许哪些节点、哪些编辑操作、如何解析/序列化、用哪个
  surface，但不决定 document 类；
- `.txt` / `.md` / `.eikon` 不是三套架构，而是同一套 document 模型上的三种 mode/codec
  （已落地，见 §3.0）；
- 主编辑区也走 document surface；`.txt` 用 text-buffer（document 节点 + 行索引）
  当存储（`.md` 的 line view 仍是只读源码回退），对外只有 document position
  （见 [迁移期规划（归档）](archive/2026-10-document-migration.md) §3.9）。

## 1. 目标骨架

```text
┌─────────────────────────────────────────────────────────────┐
│ Frame / 面板                                                 │
│  主编辑区 · 帮助 · 聊天 · 包列表 · document 窗口             │
└───────────────────────────┬─────────────────────────────────┘
                            │ 一个面板显示一个 document session
┌───────────────────────────▼─────────────────────────────────┐
│ Document surface                                             │
│  layout · caret · selection · hit test · scroll · edit ops   │
│  read-only / editable                                       │
└───────────────────────────┬─────────────────────────────────┘
                            │ 所有写操作走同一套事务
┌───────────────────────────▼─────────────────────────────────┐
│ document session                                             │
│  document + mode + undo/transaction + backend + view state   │
└───────────────┬───────────────────────────┬─────────────────┘
                │                           │
┌───────────────▼───────────────┐ ┌─────────▼─────────────────┐
│ Text backend（.txt）          │ │ Tree backend（.md/.eikon）│
│ document 节点 + 行索引         │ │ document 是 truth          │
│ （text-buffer），不是第二套语义 │ │ 块/单元格按路径寻址（UD1）  │
└───────────────────────────────┘ └───────────────────────────┘
                            │
┌───────────────────────────▼─────────────────────────────────┐
│ Mode capability                                              │
│  允许的节点 + 允许的操作 + codec + surface/view               │
└─────────────────────────────────────────────────────────────┘
```

## 2. 四条不变量

1. **Document 是编辑面，内部处理的是 Lisp 对象序列。** 命令只通过 document 操作改
   内容；存储实现只是后端，不能被命令层当成第二套编辑 API。
2. **View state 不进 document。** 光标、选区、滚动、折叠、焦点在 surface/session 上。
3. **所有编辑是事务。** 插入、删除、替换、结构操作、对象修改都进同一个事务/undo 路径。
4. **Mode 是能力边界。** 一个 mode 不能做它没有声明的事情；不能靠"命令表里没绑键"
   来充当安全/一致性边界。

> 不变量 3 的已知例外（命令外的直接编辑、跨缓冲区编辑）见 [status.md](status.md) §3.1；
> 收口计划见 [Q1-C2](archive/2026-11-Q1-engineering-health.md)，不把例外写进契约。

## 3. 数据真相的分配

### 3.0 统一现状（2026-11-06）

**顶层协议与内容模型都已统一（UD1 Stage 0–5，2026-11-05 收口）。**

- ✅ 节点协议（`text-run` / `line-break` / `inline-object` / `block`）、annotation/fragment、
  transaction/undo、document session/surface；
- ✅ 位置 = 路径 + 偏移，块/单元格可寻址；layout 盒、caret、hit-test、选区、注解、
  undo 都走同一套路径（`check-document-paths`）；
- ✅ `.md` 有 source / document 两种模式（G6）：非规范默认 source（文本即真相），
  canonical 走树文档、规范写回；
  `markdown-document` 只剩渲染投影，不再是第二份真相；
- ✅ 聊天代码/表格是 block 节点，不再摊平后按 `:code-block` / `:table-row` 反推；
- ✅ 块/单元格渲染统一（block box + cell box + `paint-block-frame`），代码块/表格可编辑。

判据：[status.md](status.md) 能力矩阵「统一 document 模型」为 ✅。残余是真实窗口的
视觉基线，以及 UD1 之外的 K3 乱序 undo（树文档 IME/搜索已由 W2 补测，2026-11-06；
离屏 30 张像素基线已随 chip 改动重建）；见
[UD1](archive/2026-11-UD1-unified-document.md) §10。

| 里程碑 | 内容 | 出口 |
| :--- | :--- | :--- |
| M0 | 顶层节点/事务/表面协议 | ✅ 已达成 |
| M1 | 路径位置协议（合成块可寻址） | ✅ UD1 Stage 1 |
| M2 | Markdown 树文档 + codec（G6 起 canonical 写回） | ✅ UD1 Stage 2 / G6 |
| M3 | 块/单元格渲染统一 | ✅ UD1 Stage 3 |
| M4 | 可编辑代码块/表格 | ✅ UD1 Stage 4 |
| M5 | 删除双真相与旧路径 | ✅ UD1 Stage 5 |

### 3.1 数据真相表

下表是**当前态**（UD1 收口后；历史差异见 §3.0）。

| 场景 | 内容真相 | document 的角色 | 保存 |
| :--- | :--- | :--- | :--- |
| `.txt` | 退化 document（text-run + line-break） | 纯文本 codec | 纯文本 |
| `.md` | canonical 文件：树文档；非规范文件：文本缓冲区 | source 模式文本即真相；document 模式 Markdown codec，规范写回 | source 原字节；document canonical Markdown |
| `.eikon` | 同一套 document 模型（各自一棵树） | 页面 codec；节点/块/对象 | `.eikon` 页面（v1） |
| 只读面板 | builder / 会话 document | 直接 document | 不保存 |

**Markdown 的两种保真**：`.md` 的 round-trip 要求高，表格、HTML、引用式链接等
不可能全部结构化。G6（2026-11-25）起：非规范文件默认按 source 模式打开（文本即
真相，字节无损）；canonical 文件走 document 模式，以节点为真相、规范写回，不认识
的语法按 `:preserve` 保留。UD1 Stage 2 起 buffer + blocks 双真相已删除；G6 起最小
重写/raw span 机制退役，`document` 模式只保证 canonical 语义
（[UD1](archive/2026-11-UD1-unified-document.md)、
[G6](archive/2026-11-G6-format-profile.md)）。

**已落地：`.eikon` 与 `.md` 是同一套模型的两种 codec**：`.eikon` 是 eikonal 自己的页面格式，
本来就允许对象、块和注解；打开时构造 document，保存时序列化。它和 `.md` 的差异是
mode/codec，不是节点模型。旧 `.eik` 后缀已退役（按纯文本打开）。

## 4. Mode 能力模型

### 4.1 能力词汇

能力用关键字集合表示，surface 和命令只问关键字，不认具体 mode 类。

| 能力 | 含义 |
| :--- | :--- |
| `:text.edit` | 插入/删除文本字符，移动文本光标 |
| `:text.markup` | 粗体、斜体、行内代码、删除线等行内属性 |
| `:inline.link` | 链接对象/链接文本 |
| `:inline.image` | 行内图片 |
| `:inline.object` | 任意行内对象（公式、图片……） |
| `:object.edit` | 进入对象内部编辑（公式结构编辑器、图片属性） |
| `:block.heading` | 标题级别 |
| `:block.list` | 有序/无序/任务列表 |
| `:block.quote` | 引用块 |
| `:block.code` | 代码块/围栏 |
| `:block.table` | 表格 |
| `:block.edit` | 块内部结构编辑（嵌套） |
| `:document.read-only` | 只读 surface（帮助、包列表、聊天转录） |
| `:selection` / `:copy` | 选区与复制；只读面板也需要 |

mode 的能力是**允许集合**，不是 UI 提示：`session-edit` 在执行前检查，不满足就报
`document-operation-not-allowed`，不产生半截事务。

### 4.2 三档 mode

| mode | 文件 | 能力 | codec | surface | backend |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `text-mode` | `.txt` | `:text.edit`，最多 `:selection` / `:copy` | plain text ↔ text/line-break | document surface | buffer |
| `markdown-mode` | `.md` | `:text.edit` + `:text.markup` + `:inline.link` + `:inline.image` + `:block.heading/list/quote/code/table` + `:block.edit` | Markdown source span（未改区域逐字保留） | document surface；块框 + annotation | tree |
| `eikon-mode` | `.eikon` | 全部，包括 `:inline.object` / `:object.edit` / `:block.edit` | `.eikon` v1（块 + 对象） | document surface；对象可命中 | tree |
| 只读 document | 帮助/包列表/聊天/主题 | `:document.read-only` + `:selection` + `:copy` + 链接打开 | 不写 | document surface | builder/document |

**注意**：`text-mode` 不是"fundamental 视图换个名字"。它必须真的拒绝 inline object、
block、结构命令；打开含对象的文件时给显式诊断，不静默降级。

**已完成（2026-11-25，G6）**：Markdown 已拆成 source / document 两个 major mode
（`markdown-source-mode` / `markdown-document-mode`）：source 文本即真相、字节无损；
document 以模型为真相、规范写回；默认按 canonical 检测选择，非规范文件留在 source。
见 [archive/2026-11-G6-format-profile.md](archive/2026-11-G6-format-profile.md)。

### 4.3 Mode API

先不加宏参数，避免 `define-mode` 的宏面继续膨胀；用 CLOS 泛型，扩展按类特化。

```lisp
(defgeneric mode-document-capabilities (mode))       ; 关键字列表
(defgeneric mode-document-editable-p (mode))
(defgeneric mode-parse-document (mode source &key path))
(defgeneric mode-serialize-document (mode document &key path))
(defgeneric mode-allows-operation-p (mode operation &key node))
```

默认方法：能力 `(:text.edit :selection :copy)`、可编辑。surface 统一由 document surface
承担——T8d 删掉了 `:view-class` / `mode-document-surface-class` 这层约定，模式不再选
surface 类。

### 4.4 Session API

`document-session` 是 surface 和 backend 之间唯一的一层：
`document + mode + backend（:buffer / :tree / :builder）+ view-state + document 事务（owner 归属）`。

`session-edit` 的顺序固定：

1. `mode-allows-operation-p` 检查；
2. 打开 document 事务；
3. 通过 document 协议插入/删除/替换/改节点；
4. 记录 object edit（如果有）；
5. 提交，通知 surface 重布；
6. 更新 caret/selection（view state，不进 document）。

命令层只调 `session-edit`；不再直接调 `document-insert` / `edit:insert-items`。

## 5. 与相邻文档

- 迁移期执行计划、阶段、门禁与风险（归档）：[archive/2026-10-document-migration.md](archive/2026-10-document-migration.md)
- 任务拆分与并行窗口：[tasks/README.md](tasks/README.md)
- 节点/位置/注解/事务协议：[document-model.md](document-model.md)
- mode 对象模型与组合规则：[mode-system.md](mode-system.md)
- 分层与关键决策：[architecture.md](architecture.md)
- 跨仓再奠基（内容/控制/验证 + harness Lisp 化）：[archive/2026-11-archive-batch2.tar.gz](archive/2026-11-archive-batch2.tar.gz)
- 能力现状与缺口：[status.md](status.md)
- 工程健康度 Q2（验证可信 / 失败可见 / 面积机制）：[engineering-roadmap.md](engineering-roadmap.md)
- 编辑面 Q3（Genera 线：presentation/accept/displayer/文档槽/agent handle）：
  [editing-roadmap.md](editing-roadmap.md)
- eikon style 分层与书籍规模（BK1，completed：窗口判据 P0–P2）：
  [archive/2026-11-BK1-eikon-styles.md](archive/2026-11-BK1-eikon-styles.md)
- `.eikon` 单文件大文档 20MB+（EL1，completed；BK1 P6 拆到这里）：
  [archive/2026-11-EL1-eikon-large-files.md](archive/2026-11-EL1-eikon-large-files.md)
