# 架构与决策

> 状态：current；最后核对：2026-12-06（光标移动 path/kernel 收口；归档/包边界/系统计数复核；验证口径 2026-12-03）；实现核对仍为 2026-11-30（LR3 backend、LR14–LR18 布局、LR17 lisp 缩进、CR1 局部重画与 GF1 字形回退后的现行实现核对）。

> 2026-12-03。§1.4 明确**不设门禁**：本地检查是按需探针，不阻断提交，也不当验收
> 证据（见 [no-gates.md](no-gates.md)）。
>
> 2026-11-10。§2.1 层表与 §3.3 模式职责对齐当前实现：`eikonal.editor.fundamental-view`
> 与行缓存已随 T8 删除；显示一律走 document surface，mode 只决定能力/命令。
> 
> 2026-11-02。§1.4 明确开发模型：作者 = 唯一用户 = 唯一维护者；本文所有「不为
> 第三方 / 不追上游」的取舍都以它为前提。
> 
> 2026-11-07。§1.0 明确长期定位是「个人工作室」，不是「类 Emacs 平台」。
> 
> 2026-10-25。本文只写**当前架构、边界与取舍**：目标、分层、核心对象、包与运行时、
> 关键决策。能力状态与缺口见 [status.md](status.md)，document 目标模型见
> [document-model.md](document-model.md)，document-first 的骨架与阶段见
> [2026-11-roadmap.md](archive/2026-11-archive-batch5.tar.gz)，扩展做法见 [extending.md](extending.md)。

## 0. 一句话

**document 是一个连续的 Lisp 节点序列，GUI 只是按规则把它投影出来，命令按规则修改
这些节点。** 文本、富文本、图片、公式、链接都是节点；语言支持、对象类型和上层功能以
包的形式接入，核心保持语言中立。

## 1. 目标与边界

### 1.0 长期定位：个人工作室，不是平台

eikonal 是作者的个人工作室/工作台，不是要长成 Emacs 的对外平台。作者、用户、维护者
是同一个人（§1.4）；编辑、聊天、agent 与包系统共享命令、对象与自省机制，是因为作者
每天要在同一个进程里做这些事，不是为了迎接第三方。

判断一个能力属于「工作台」而不是「外挂」，看三条：

1. **它是命令，不是旁路**：能力通过命令注册，可被键绑定、可被脚本调用，而不是只有某个
   界面能触发。命令层见 [command-layer.md](command-layer.md)。
2. **同一命令，三个调用者**：键盘、Lisp 脚本、agent 调同一个 command；agent 的工具是
   命令的包装，不是平行的第二套 registry。
3. **工作台认识自己**：运行中的定义、文档、缓冲区、模式、键位、会话都能被
   `describe`/`apropos`/`xref` 查询；能被查询的东西，才谈得上被安全地改写。

与 Emacs 相比，像的地方是「可编程、可自省、可自举」；不同的是 document 是结构化的
Lisp 对象图（Emacs 是文本）、agent 是原生居民（每个目录/文件一条会话）、自省同时覆盖
文档与运行时。能力边界仍见 1.2；编辑面骨架见 [2026-11-roadmap.md](archive/2026-11-archive-batch5.tar.gz)；原平台路线见
[2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz)（2026-11-07 起降级为个人排序参考）；
agent 侧的自省规划见 eikonal.harness 的 `docs/history/2026-12-harness-history.tar.gz`（`platform-introspection-plan.md`）。

**对外承诺的前提（2026-11-07）**：只有出现第二个用户或第二个维护者，才谈 API 冻结、
第三方包、公开文档与生态。在那之前，「平台 / L3 / 生态」不作为目标，也不作为验收口径；
`eikonal.api` 的分层只是作者自己的共享面记录（见
[api-stability.md](api-stability.md)）。出现第二个用户时先改 §1.4，再谈对外承诺。

### 1.1 要做的

- **编辑**：打字与光标、命令与键绑定、多窗口 / 分区 / 切缓冲区。
- **内置对象**：文本、富文本、图片、公式、链接；能逐字编辑，也能作为整体指认。
- **多种序列化**：纯文本（UTF-8）、Markdown、文档页面（`.eikon`）都是同一套
  document 模型的 codec；UD1 起 `.md` 也走树文档。G6（2026-11-25）起 `.md`
  分 source（文本即真相，源保真）与 document（模型即真相，canonical 写回）两种
  模式，不再默认承诺字节保真。
  格式不决定节点模型。
- **聊天**：每个目录/文件对象挂一条 AI 会话；聊天是语言中立的后端协议，
  harness 是可选的同进程后端。
- **语言支持**：宿主 Common Lisp 内置（`eikonal.lisp-mode`，`.lisp` / `.asd` 随核心
  构建，`EIKONAL_PACKAGES=0` 时也在）；Markdown 与以后的语言走包。
- **可验证**：能力尽量有 headless 审计；窗口/键鼠路径另有真窗口探针。

### 1.2 明确不做

- 不做沙箱：包就是用户权限下的 Lisp 代码。
- 不替代 ASDF / Quicklisp：运行时层只补 eikonal 自己的元数据、生命周期与公共 API。
- 不承诺完整热卸载：ASDF 没有 unload，能撤的是注册表。
- 不做非 Lisp 包。
- 不做 MCP server / 外部 agent 接入：agent 与编辑器同进程，工具就是函数调用，
  没有外部调用者需要协议适配。
- 不把 dsh 的 JS workflow 引擎搬进来；需要流程时扩原生 Lisp workflow。
- 不做对外平台/生态：不承诺第三方兼容、不运营社区、不做网络包索引 / 应用商店。
  出现第二个用户时先改 §1.4，再谈这些。

### 1.3 四条不变量

1. **核心只内置宿主 Lisp**：`eikonal.editor` 不依赖第三方语言分析器或语言包；唯一
   内置的语言模式是宿主 Common Lisp（`eikonal.lisp-mode`，见
   [LM1](archive/2026-11-LM1-lisp-mode.md)）。编辑器要编辑自己的源码，agent 要在宿主
   image 里求值；这是明确的例外，不是把语言支持搬回核心。
2. **公共 API 是包契约**：新包依赖 `eikonal.api`，document 节点协议可直接依赖
   `eikonal.document`；不碰 `eikonal.editor.base::` / `eikonal.base::` 这类内部符号；
   清单里的 `:API-VERSION` 对不上就拒绝加载。可安装包（markdown / pdf / ebib / latex）
   都声明 `eikonal.api`；eikon、math、image、sketch 已在 core 仓内；rich-text、hyperlink、smex 已入核
   （`code/rich-text/`、`code/smex/`），直接依赖 editor.base / clim；`eikonal.lisp-mode`
   也随核心，不走包清单。
3. **Document 是唯一编辑契约与语义真相**：所有内容修改走 document 事务；正文、对象、
   块、注解的语义都在 document 里，view 不持有第二份正文，只持有光标/选区/滚动/折叠
   这些 view state。格式是 codec，mode 只决定能力/命令；显示一律走 document surface。块是一等节点，块内位置
   是路径（见 [UD1](archive/2026-11-UD1-unified-document.md)）。存储就是 document
   节点树：`text-buffer` 存纯文本，tree document 存 `.md` / `.eikon`；没有第二套
   后端。写路径见 [document-contract.md](document-contract.md)。
4. **对象是上下文，界面是投影**：目录/文件是对象，标签页、聊天、模式行都是它的展示；
   聊天模型与 GUI 分离。

### 1.4 开发模型：作者 = 唯一用户 = 唯一维护者

**eikonal 只有一个作者、一个用户、一个维护者；这是项目的最终定位，不是「暂时没有
社区」的过渡状态。** 下面这些取舍都由它推出；要改变它，先改这一节，再改代码。
项目的成功标准是作者自己的日常使用与可维护性，不是用户数、star 数或第三方包数量。

- **不为第三方兼容性付费。** `eikonal.api` 是四个同级包与作者自己的共享边界，不是对外承诺。
  破坏性改动直接改调用点、四个包同步升版，不保留弃用周期，也不写 shim。清单里的
  `:API-VERSION` 仍保留 —— 它挡的是「包要求比核心新」的误加载，不是兼容承诺。
- **不为假想的贡献者做流程，也不设门禁。** 不接 CI、不做多平台构建矩阵、不写
  贡献者指南、不要求「绿灯才能提交」。本地 `make test` / `make smoke` /
  `make test-fast` 都是**按需探针**：绿不代表可以交付，红也不阻塞提交；
  它们是工具，不是关卡。2026-12-07 起文本扫描器（style/docs/error-policy/
  release-check）已删除。见 [no-gates.md](no-gates.md)。
- **功能排序按作者自己的工作流。** 没有投票、没有「用户要什么」的需求池；一个能力
  先解决作者当天的问题，再谈通用性。
- **上游不是维护对象。** `eikonal.clim` / SDL2 绑定按 vendored 依赖处理：锁 commit、
  记本地 patch、不追上游合并；bug 本地修。见 [COMPATIBILITY.md](../COMPATIBILITY.md)。
- **安全边界按「可信本地用户」设定。** `.eikon` 页面是可执行 Lisp，包就是用户权限
  下的代码；不建沙箱、不做打开页面的信任提示。出现第二个用户时重新评估这一条。
- **删除优先于兼容。** 单人项目最大的优势是能删代码；旧路径、旧格式、旧 API 在确认
  没有第二个调用者后直接删。
- **验收靠试用，不靠 diff 评审，也不靠门禁（2026-11-06 / 2026-12-03）。**
  agent 改完先在活窗口里用一次，再直接提交；人用真实窗口判定接受与否，不接受就
  继续改或 `git revert`。提交信息写实际动作（编译/加载/试用/未跑），探针结果只是
  信息；改探针的提交与功能改动分开。

它**不**意味着：

- 文档可以不准。单人项目里文档的读者是「三个月后的作者」，事实源漂移仍然是 bug；
- 测试可以省。测试是探针、调试工具、可执行文档；该写时写，该跑时跑，但不要把它
  当保证，也不要把它变成关卡；
- 设计可以不写理由。「作者记得」是最不可靠的文档，关键决策仍要落在文字里。

**唯一的重新评估条件**：出现第二个用户、第二个维护者，或需要对外承诺 API/格式
兼容时，先改这一节，再改代码。除此之外，不把「平台/生态」当目标。

## 2. 总体架构

```
┌──────────────────────────────────────────────────────────────────┐
│ 应用层  eikonal.editor（frame、窗口/分区、命令、聊天面板、帮助、包 UI）│
├──────────────────────────────────────────────────────────────────┤
│ GUI 基础 eikonal.editor.base（文本窗格、布局、命令表、renderer、对象） │
├──────────────────────────────────────────────────────────────────┤
│ 编辑核心 eikonal.base（缓冲区、视图/分析器、装饰、模式、钩子、undo、    │
│           kill ring、文件 I/O、text-buffer / tree document）          │
├──────────────────────────────────────────────────────────────────┤
│ document eikonal.document（节点/位置/范围/注解/片段/事务，纯协议）     │
├──────────────────────────────────────────────────────────────────┤
│ 存储/协议 eikonal.buffer / buffer-storage / mode / page / file-io     │
├──────────────────────────────────────────────────────────────────┤
│ 折叠    eikonal.fold（展开状态 + 相邻分组，纯 CL，无 UI/聊天依赖）     │
├──────────────────────────────────────────────────────────────────┤
│ 复用层  eikonal.clim.esa（ESA）、text-editing、print-items          │
├──────────────────────────────────────────────────────────────────┤
│ 渲染层  eikonal.clim（CLIM fork）+ eikonal.sdl2                     │
├──────────────────────────────────────────────────────────────────┤
│ 条件    eikonal.conditions（条件根 + noted-error 策略，无内部依赖）   │
└──────────────────────────────────────────────────────────────────┘

侧翼：
  eikonal.chat / eikonal.chat.harness   聊天模型与可选后端
  eikonal.package + eikonal.api         归档/依赖/安装 + 运行时发现/生命周期 + 公共 API
  eikonal.theme                         命名 face 与可加载主题
  eikonal.markdown                      可选包（同级 checkout）
  eikonal.eikon / math / image / sketch core 内置文档与内容子系统
  eikonal.rich-text                     核心内容样式系统
  eikonal.math.typesetting              math 子系统私有的 TeX 数学排版引擎
  eikonal.project                       ASDF 图/文件元数据查询（开发工具，按需加载）
```

`eikonal.theme` 是 `eikonal.editor.base` 的依赖（不是可选侧翼）；列在这里只是把它与
语言包分开。`eikonal.package`、`eikonal.api` 仍是按需加载。

依赖方向只有一个：上层依赖下层。`eikonal.editor` 不依赖 `eikonal.package`；包 UI
在运行时按需加载包系统，核心镜像里没有包也能构建。`eikonal.api` 是**公共边界层**
（facade）：依赖 base / document / theme / package（PB1 后不含 editor / chat），
反向不成立。

**注意：聊天模型是应用层依赖。** `eikonal.editor` 依赖 `eikonal.chat`（会话、消息、
锚点在 GUI 里用），但 `eikonal.editor.base` 不再依赖它：文本窗格、命令表、renderer
可以单独构建。真正可选的是 `eikonal.chat.harness` 后端；侧翼的意思是「不参与基础
编辑循环」，不是「可以不要」。

### 2.1 分层职责

| 层 | 系统 | 职责 |
| :--- | :--- | :--- |
| 渲染 | `eikonal.clim*`（含 `eikonal.sdl2` 包） | 窗口、绘图、字体、事件、presentation |
| 复用 | `eikonal.clim.esa`（单系统，在 CLIM 仓）、`eikonal.text.editing`、`eikonal.utilities.print-items` | Emacs 风格框架、编辑操作协议、对象摘要 |
| 条件 | `eikonal.conditions` | 条件根（`eikonal.error` 与 bug/user/environment 词汇）与 noted-error 策略；**不依赖任何 eikonal 系统**，是系统图最底层 |
| document | `eikonal.document` | 节点、位置、范围、注解、片段、事务、undo；不依赖 CLIM |
| 存储/协议 | `eikonal.buffer`、`eikonal.buffer-storage`、`eikonal.mode`、`eikonal.page`、`eikonal.file-io` | 缓冲区、存储后端、模式注册、页面 codec、文件格式；ASDF 里是五个系统，概念上在 base 之下 |
| 折叠 | `eikonal.fold` | 展开状态（按 key 记、全展/全收）与相邻项分组；纯 CL，不依赖 base/chat/document/CLIM |
| 核心 | `eikonal.base` | 缓冲区（text-buffer / tree document）、视图协议、decorations、模式、钩子、undo、kill ring、对象、文件读写 |
| 宿主 Lisp | `eikonal.lisp-mode` | `.lisp` / `.asd` 模式、reader、`in-package` 跟踪、eval-defun 边界、font-lock/结构高亮、`mode-indent-line` 缩进；核心自带，不走包清单 |
| GUI | `eikonal.editor.base`、`eikonal.editor` | document surface、布局（`frame-layout` 宽度模型 + `relayout-frame` 唯一入口）、命令表、模式接线、文件、帮助、聊天面板、包 UI |
| 聊天 | `eikonal.chat`、`eikonal.chat.harness` | 会话模型/后端协议（GUI 依赖）；harness 是可选后端 |
| 包系统 | `eikonal.package`、`eikonal.api`、`eikonal.markdown`（同级包） | 归档/依赖/安装、运行时发现/生命周期、公共 API；eikon/math/image/sketch 已入 core |
| 主题 | `eikonal.theme` | face 与主题 |
| 排版 | `eikonal.typesetting` | 文本盒模型、度量、断行、索引、查询（不依赖 CLIM） |
| 排版绘制 | `eikonal.typesetting.clim` | CLIM 后端：`clim-metrics`、样式上下文、`render-text`、`paint-typeset-layout`、行内对象与块框；GUI 与导出共用，不依赖 editor |
| 输出 | `eikonal.export`（`code/export/`） | 已排版 layout → PNG/SVG/LaTeX 文件；页面模型、行分页、离屏 raster 与 SVG painter；LaTeX 语义投影薄封装 |
| 数学排版 | core `eikonal.math` 的 `typesetting/` 模块 | TeX 盒树、sp 定点几何、SVG 输出（math 子系统私有） |
| 工具 | `eikonal.project` | ASDF 图 + 文件元数据（文件头/包/顶层定义）的按需查询面；开发工具，不参与运行时分层，第一次查询时才加载 |

逐系统的依赖边（含 `eikonal.editor/*` 子系统与 `eikonal.project`）由 `make systems` 从
`.asd` 生成：[systems.md](systems.md)。`make systems` 只重生成、不核对漂移；
不要在本文手抄系统清单——它是投影，不是真源。

### 2.2 Document / mode / codec / view

同一个 document 模型有四种角色，不要混：

| 角色 | 回答什么 | 不做什么 |
| :--- | :--- | :--- |
| **document** | 内容的节点树（文本/对象/块/注解） | 不存光标、滚动、折叠、焦点 |
| **mode** | 能做什么：capabilities、命令、键位 | 不决定 document 类，不拥有第二份正文 |
| **codec** | 怎么读写：Markdown / `.eikon` 页面 / 纯文本 | 不定义模型，不把格式差异带进节点 |
| **view** | 怎么显示：源码视图 / 渲染视图、框、单元格、padding | 不生成补白文本节点，不写 document |

`.md` / `.eikon` 的差异是 mode + codec，不是节点模型；聊天/编辑区/帮助/包列表都是
同一套模型的 view。块级与格式间已由 UD1 收口（2026-11-05），见
[UD1](archive/2026-11-UD1-unified-document.md)。

## 3. 核心设计

### 3.1 缓冲区、document 与 surface

- 存储是 **document 节点树**：`.txt` / scratch 走 `text-buffer`（行级节点 + 增量行
  索引，一个 item 可以是字符或对象），`.md` / `.eikon` 直接用 tree document；
  `eikonal.typesetting` 排盒，`document-surface-pane` 负责绘制、光标、选区与命中。
  默认 scratch **是 eikon 格式**：`make-scratch-buffer` 把它的外部表示记成
  `:document`（盘上还没有后缀可问，但内容就是页面，存成 `.eikon` 时对象原样带走）。
  **模式跟着格式走**：`DEFAULT-SCRATCH-MODE` 在 eikon 包登记时给 `eikon-mode`（没有该
  包就 `text-mode`），写进 `BUFFER-MODE`；开窗的 `*scratch*` 与 `C-M-N` 共用它，底部
  info 行与 session 因此读到同一个模式（2026-11-21 前只改格式，模式那半边没跟上，
  info 行一直回落到 `fundamental`）。
- **两种存储、一种形状**（UD2，2026-11-22）：`text-buffer` 与 `tree-document` 的页面
  元素 ↔ 节点只有一套映射（`code/page/page-codec.lisp`；节点函数在
  `code/page/page-nodes.lisp`），形状由
  `DOCUMENT-SHAPE` 规范投影；命令层用 `DOCUMENT-MODIFIED-P` / `DOCUMENT-READ-ONLY` /
  `DOCUMENT-SAVE` 等泛函数，不再写 `(typep document 'tree-document)`。块只允许
  tree/simple-document，插进 text-buffer 由页面 codec 明确拒绝
  （`DOCUMENT-PAGE-INCOMPATIBLE`）。见 [document-model.md](document-model.md) §2.1.1。
- 没有 Cluffer，也没有 buffer→document 的 adapter；命令只改 document。
- T8 之后没有独立的语法 view/analyzer 层；`:view-class` / `:view-maker` /
  `:analyzer-class` 已从模式定义中删除，编辑面由 document surface 承担。
- 布局按 typeset 的盒/行/块（行粒度是永久边界，不是 Cluffer 遗留）；line view 是
  可读源码的回退，不再是独立渲染器。
- 几何查询是光标、滚动、命中、选区的同一套坐标：内容行索引
  （`layout-content-lines` / `layout-line-index`）加停靠点几何
  （`layout-stop-geometry` / `layout-gap-at-pixel`）。左右移动直接走
  `document-gap-prev` / `-next`，上下移动在内容行上走一行再按目标列重新命中；
  不再有扁平和路径两套 caret 几何。光标移动走 `DOCUMENT-SURFACE-MOVE`
  （unit + direction）与唯一写入口 `DOCUMENT-SURFACE-APPLY-CARET`；
  dired/chats 只注册 `:entry` / `:heading`。

### 3.2 文档对象

| 对象 | 实现 | 编辑方式 |
| :--- | :--- | :--- |
| 文本 | 普通字符 item | 逐字编辑 |
| 富文本 | 字符 + decorations（`:text-style` / `:ink` / `:background-ink` / `:presentation`） | 文字可逐字编辑，属性随编辑移动 |
| 图片 | 行内对象，按路径延迟解码，缺 reader/缺图时画占位框 | 作为一个整体移动/删除 |
| 公式 | `eikonal.math` 的 `formula`，度量与绘制来自 typesetting | 整体指认；结构编辑有自己的命令 |
| 超链接 | core `eikonal.hyperlink` 的 `hyperlink-object`，渲染成链接色文本 + presentation | 整体指认，`*open-link-function*` / `open-link` follow 打开 |

它们都经 CLIM presentation 呈现，能作为命令参数被指认。core 只内置
`:plain-text` / `:rich-text` / `:foreign`；`:math-formula` / `:image` / `:link` 等
kind 由对应包在加载时登记。

### 3.3 模式与命令

- **major mode**：决定基础命令表、变量默认值与 document 能力；一个缓冲区一个。
- **minor mode**：只叠命令表/钩子，不改 document 能力；可开多个，`DEFINE-GLOBAL-MINOR-MODE`
  对所有缓冲区生效。
- 命令表按「局部 minor → major → global minor → 全局表 → 默认」叠；顺序由 priority
  与定义序决定，不依赖用户开启顺序。
- 模式切换跑 `<名字>-HOOK`；打开文件按显式 modeline → 目录 `.eikonal-modes` →
  精确文件名 → shebang → 后缀自动选 major mode。
- 模式/扩展/命令都记定义来源（`SOURCE-LOCATION` / `COMMAND-SOURCE`），帮助系统与
  `M-x` 都靠它。
- 命令有可见性：`DEFINE-USER-COMMAND` 产生无 `COM-` 的用户命令，
  `DEFINE-INTERNAL-COMMAND`（以及默认的 `DEFINE-COMMAND`）产生不进 M-x/用户帮助的
  `COM-` 内部命令。详见 [command-layer.md](command-layer.md)。

### 3.4 编辑基础设施

- **decorations**：挂在缓冲区外的属性区间（行/列），新覆盖旧；框架认识
  `:text-style` / `:ink` / `:background-ink` / `:presentation`，其余原样携带。
- **undo/redo**：按命令分组，记录 document 事务的逆操作；装饰与对象编辑也进历史
  （Cluffer 的旧 undo 引擎与 `code/base/undo.lisp` 已删）。
- **kill ring**：全局一份，条目是 `document-fragment`（节点 + 注解 + 来源）；
  纯文本只是它的投影，系统剪贴板仍只走纯文本。
- **补全**：`COMPLETION-FUNCTIONS` 提供 `(buffer point) -> spec`；base 不认识 UI，
  GUI 负责会话、浮层与循环。
- **搜索/替换**：字面量增量搜索、`M-r` 字面量替换、`M-q` 正则替换。

### 3.5 文件表示

在目标上，同一套 document 模型的多种序列化由后缀/mode 分派：

- **纯文本**（UTF-8）：退化 document（text-run + line-break），写出去就是正文本身。
- **Markdown**：`markdown-mode` 的 codec；G6 起分 source / document 两种模式：
  非规范文件默认 source（文本缓冲区，字节无损），canonical 文件走树文档并规范写回
  （[UD1](archive/2026-11-UD1-unified-document.md)、
  [G6](archive/2026-11-archive-batch5.tar.gz)）。
- **文档页面**：`.eikon`（v1，EF1）。一个页面是带页头的 Lisp 形式：

```lisp
(preamble :version 1 :requires ("eikonal.math"))
(document
  "第一行"
  :line
  (math-formula (seq 'x #\= 1)))
```

元素是字符串、`:line`、块与对象；对象写成自己的构造函数名加参数，由 CL 标准的
`make-load-form` 给出，并且构造器必须在页面白名单里登记。读页面只在白名单内解释，
缺 provider / 未登记 / 运行时失败都变 `placeholder-object`，不执行任意代码；写端从
内容推导 `requires`。页面从 document 的节点 + 注解序列化，纯文本是退化 document；
旧 `.eik` 后缀已退役（2026-11-14），按普通纯文本打开。

> **2026-11-25 MC1**：示例里的 `'(= x 1)` 是旧 quoted-list 写法，现在直接拒绝；
> 不保留迁移入口/兼容层（.eikon 格式没有历史债务）。新写回是构造器 +
> `math-*` 语义节点；页面
> 算符只是字符原子（这里 `#\=`），没有 relation/infix 分组：
>
> ```lisp
> (eikonal.math:math-formula
>  (eikonal.math:seq (eikonal.math:var "x") #\= 1))
> ```
>
> `big` 无 body，上下限走 `sub`/`sup`，积分体是 `seq` 兄弟；页面用
> `(preamble :requires …)` 声明 provider，正文不必写前缀。MC1a/MC1b/MC1d 已落地，
> MC1c（编辑引擎迁节点）已在 MI3 窗口完成（2026-11-25）。见
> [archive/2026-11-MC1-math-constructors.md](archive/2026-11-archive-batch5.tar.gz)。

### 3.6 聊天

- 模型与界面分层：`eikonal.chat` 管会话、消息、落盘、**折叠策略**（哪些折、摘要写什么）、
  Markdown；GUI 管窗格、输入框、状态行、命令、画框与命中。
- 折叠的**机制层**是核心系统 `eikonal.fold`：`fold-state` 记展开状态，
  `fold-group-adjacent` 把相邻的可折项并成一组；它只依赖 CL，不认识消息或 CLIM。
  GUI 的状态适配在 `chat/chat-fold-state.lisp`，聊天策略仍在 `eikonal.chat` 的
  `fold.lisp`。
- 每个目录/文件对象是锚点；同一锚点共享一条会话，工作目录取锚点目录。
- 后端是协议：自带假后端不发请求；`eikonal.chat.harness` 把隔壁 harness 同进程接进来，
  装 minimal（问答）或 standard（文件、shell、搜索、技能、plan/goal）两档。
- 随回合带给模型的只有当前页面正文（缓冲区或 `.md` / `.eikon` tree document），且只在它
  跟盘上那份不一样时带。

### 3.7 数学排版

`eikonal.math.typesetting` 逐过程对照 `tex.web`：节点模型、盒打包、可伸缩定界符、
`mlist_to_hlist`、数学间距；几何用 sp 定点整数，输出 TeX 盒树或 SVG。
`eikonal.math` 把公式做成行内对象，用 CLIM 遍历盒树绘制。它是独立库，见
[../code/math/typesetting/README.md](../code/math/typesetting/README.md)。

## 4. 包与运行时

### 4.1 为什么是包

核心只带 document surface（text-buffer / tree document）与通用命令表；语言、对象类型和上层功能都可能拖进大批依赖。
把「核心」与「某门语言/某类对象」分开，核心才能保持小、可构建、可审计。

用户可见的单位是 **package**（和 Emacs 一样）：它有名字、版本、依赖、归档和安装目录。
把包装好之后再**加载**，运行时才会注册模式、命令、钩子 —— 这一层也由
`eikonal.package` 负责；同一个 `package-desc` 兼作运行时描述符。

### 4.2 模型：目录 + 清单 + ASDF

一个包是一个目录：

```
../eikonal.my-lang/
  eikonal-package.sexp       ; 名字、版本、依赖、系统、主题、模式、文件类型
  eikonal.my-lang.asd        ; 自己的 ASDF 系统
  packages.lisp / mode.lisp / view.lisp ...
```

清单只是元数据；加载仍走 ASDF。`eikonal.package` 同时负责“装哪一个版本、依赖怎么排、
装到哪个目录”和运行时发现/加载/生命周期，`eikonal.api` 负责公共符号面。详细写法见 [extending.md](extending.md) 与
[package-system.md](package-system.md)。

| 词 | 指什么 | 生命周期 |
| :--- | :--- | :--- |
| **package** | 安装/分发单位：归档、版本、依赖、安装目录 | install / delete / upgrade |
| **runtime** | 包被激活后注册进镜像的模式、命令、钩子 | load / unload |

语言包与 `eikonal/` 同级 checkout（`../eikonal.<name>/`），默认不加载；
非同级 checkout 的包放 `~/.eikonal.d/packages/<name>-<version>/`。

### 4.3 发现与加载

启动/按需扫描：

- `EIKONAL_PACKAGE_PATH` / 同级 checkout 的目录
- 包管理器安装的 `~/.eikonal.d/packages/*/`
- 内置主题 `code/themes/*/`

后扫到的同名包覆盖先扫到的。发现只登记元数据；`load-package` 才 `asdf:load-system`。
`M-x list-packages` / `load-package` / `unload-package` 是界面入口。

### 4.4 生命周期与 API 版本

- `runtime-api-version` 当前为 **15**；清单 `:api-version` 大于它时拒绝加载。
- `register-package-lifecycle` 登记 `:initialize` / `:teardown`；加载后跑初始化，卸载前清理。
- `unload-package` 摘模式、文件类型、钩子，状态记 `:disabled`；ASDF 代码仍在镜像里。
- 卸载会摘掉包登记的命令与按键（`retire-package` → `%remove-runtime-command`）；
  禁用状态落盘到 `~/.eikonal.d/runtime-packages.sexp`（启动读回），安装/升级/删除后
  `package-lock.sexp` 原子刷新。包间依赖在**安装层**解析（`:requires` + 事务），
  运行时加载器也按 `:requires` 递归加载（依赖先于被依赖者）。

### 4.5 边界

包的公开入口是 `eikonal.api`；document 节点协议可以直接依赖 `eikonal.document`
（它是 document 协议层，不是 `eikonal.base` / `editor.base` 内部系统）。CLIM 自己的
公开 API 仍可直接用；`eikonal.base` / `eikonal.editor.base` 是内部系统，包不许引用。
四个可安装包（markdown / pdf / ebib / latex；eikon、math、image、sketch 已在 core 仓内）
都声明 `eikonal.api`；rich-text、hyperlink、smex 已入核，直接依赖 editor.base /
clim。公共 API 已导出 inline-object、decoration、document 模型与 renderer 协议。

**边界现状（2026-12-01）**：跨仓 `check-package-api-boundary` 已退役，`make packages`
不再检查四个包的 `::`；测试里仍有 7 处 `eikonal.*.base::` 作为已知债保留。
markdown 等包直接使用 `eikonal.document` 是 document 协议依赖，不算内部边界。

**分层按个人工作室口径（2026-11-07 收缩）**：`:stable` 只覆盖被两个以上包共用、
或 `documentation/extending.md` 写到的面（当前数字见 [status.md](status.md) §3.3）；单包私有的管道符号在
`:internal`，仍导出但不承诺。`check-api-surface` 保证没有两个包共用一个 `:internal`
符号：第二个包开始用它，就必须升到 `:stable`。

### 4.6 包层：eikonal.package

`eikonal.package` 是 Emacs `package.el` 的实用子集：目录归档、`archive-contents.sexp`、
版本约束、依赖图、安装事务、`selected.sexp`，以及运行时发现/加载/生命周期。它不替代
ASDF，也不接管编译：

- 归档只读清单，发现阶段不加载代码；
- 依赖解析成“依赖在前”的描述符列表，冲突时回溯换版本；
- 安装先复制到暂存目录并校验，全部成功才移入
  `~/.eikonal.d/packages/<name>-<version>/`，失败回滚；
- 装完登记 ASDF `.asd` 与运行时清单，但包仍是 `:declared`，要 `package-load` 才加载；
- 启动时默认 `:selected`（只加载显式选择的包；`auto-load.sexp` 可存 `:none` / `:all`）；
- `M-x list-packages` 是可标记包菜单，支持批量安装/删除/升级；
- 删除拒绝有依赖者的包，且只摘注册与安装目录（ASDF 没有 unload）。

详见 [package-system.md](package-system.md)。

### 4.7 主题层：eikonal.theme

`eikonal.theme` 把“颜色/字体”从绘制代码里拆出来：face 是命名样式，主题是可按顺序
叠加的 face/变量设置。`deftheme` / `custom-theme-set-faces` /
`custom-theme-set-variables` / `load-theme` / `disable-theme` 照 Emacs 的形状。

- face 规格支持 `(条件 . 属性)`、`:inherit`、用户覆盖；
- 后启用的主题优先，停用后自动回落；
- 装饰可以写 `:face`，布局时再解析，所以换主题不用重解析 document；
- 编辑器注册主题变化钩子，递归遍历 frame 窗格、换底色、丢布局缓存、重画；
- 主题可以随包分发，`theme-load-path` 包含已安装包目录。

详见 [theme.md](theme.md)。

## 5. 关键决策

| 决策 | 理由 |
| :--- | :--- |
| document 是唯一内容真相，GUI 是投影 | 对象、注解、顺序只有一份；面板只做 view + 命令 |
| 格式是 codec，mode 是能力 | 在目标上，`.md` / `.eikon` 解析到同一套模型；不再为格式造第二套模型 |
| kill ring 存 document-fragment | 连续节点 + 注解才是「复制一段文档」；纯文本只是投影 |
| 先用适配器迁移 Cluffer/decorations（历史，DS1 P4 已删适配层） | 不一次性重写编辑命令；每阶段保持审计通过 |
| 包用目录 + 清单 + ASDF | 清单可枚举/可审计，加载仍走成熟的 ASDF |
| 包管理器只做分发层 | 版本/依赖/安装是 ASDF 不回答的问题；编译与加载仍交给成熟工具 |
| 主题只做 face/变量，不做完整 UI | 绘制点按需接线；不为了“换肤”重写所有面板 |
| 核心只内置宿主 Lisp | 第三方语言仍是可选包；宿主 Lisp 是编辑器自身与 agent 的工作语言，放核心避免 API/安装门槛（LM1） |
| 聊天模型与 GUI 分离 | 模型可测、可换后端；harness 是可选系统 |
| 定位是个人工作室，不是平台 | 不追第三方/生态；流程、API 与文档都按单作者优化；平台语言只保留在「个人可扩展」意义上 |
| 数学排版照 tex.web 移植 | 数值可核对、可快照；不重新发明盒模型 |
| 数学输入只服务排版，不追求公式语义完备 | TeXmacs 要保证公式在数学上成立并补隐式乘法；eikonal 只把用户写出的符号排出来，空格是分隔符，不替用户补不可见运算符（2026-11-23） |
| 大文件按分节维护，不强行拆 | 先保行为，再按 `;;; ---` 边界拆 |

## 6. 相关文档

- [status.md](status.md)：现在到哪一步、还缺什么
- [document-model.md](document-model.md)：document 目标模型与迁移
- [extending.md](extending.md)：加语言 / 加对象 / 打包含
- [theme.md](theme.md)：face 规格、主题文件、叠加与接线
- [package-system.md](package-system.md)：归档、依赖、安装事务与包命令
- [mode-system.md](mode-system.md)：模式细节
- [rich-text.md](rich-text.md)：decorations / segment / 行内对象
- [chat.md](chat.md)：聊天窗格与后端
- [help-system.md](help-system.md)：`C-h` 帮助系统
