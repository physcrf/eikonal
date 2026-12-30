# 架构与决策

> 状态：current；最后核对：2026-12-30。只写**当前架构、边界与取舍**。能力状态见
> README.md，document 模型见 [document-model.md](document-model.md)，扩展做法见
> [extending.md](extending.md)，验证口径见 [no-gates.md](no-gates.md)（不设门禁）。

## 0. 一句话

**document 是连续的 Lisp 节点序列，GUI 把它投影出来，命令修改这些节点。** 文本、富
文本、图片、公式、链接都是节点；语言、对象类型与上层功能以包接入，核心保持语言中立。

## 1. 定位与不变量

eikonal 是作者的个人工作室，不是对外平台（作者、用户、维护者同一个人）。能力属于工作台
的判断：它是可注册、可键绑定、可脚本调用的**命令**；键盘、Lisp、agent 共享同一个
command；运行中的定义、文档、缓冲区、模式、键位、会话都能被 `describe`/`apropos`/`xref`
查询。只有出现第二个用户或维护者才谈 API 冻结、第三方包与生态；在那之前 `eikonal.api`
只是作者共享面记录（见 api-stability.md）。上游 `eikonal.clim` / SDL 绑定按 vendored 依赖
处理：锁 commit、记本地 patch、不追上游（见 `dev/deps.sexp`）。

不做：沙箱；替代 ASDF/Quicklisp；完整热卸载；非 Lisp 包；MCP server/外部 agent 接入；
外部 workflow 引擎；对外平台/社区/网络包索引。

**四条不变量**

1. **必载核心只内置宿主 Lisp**：`eikonal.editor` 不依赖第三方语言分析器/语言包；必载
   闭包里唯一的语言模式是宿主 Common Lisp，因为编辑器要编辑自身源码、agent 要在宿主
   image 里求值。`.eikon` 与 Markdown 作为内容子系统随 core 仓分发，由内容闭包按需加载。
2. **公共 API 是包契约**：新包依赖 `eikonal.api`，节点协议可直接依赖
   `eikonal.document`；不碰 `eikonal.editor.base::` / `eikonal.base::` 等内部符号；清单
   `:API-VERSION` 高于运行时版本就拒绝加载。运行时包（当前清单见
   [package-index.md](package-index.md)）多数声明 `eikonal.api`（`rag` 只依赖 `uiop`）；
   eikonal.markdown、eikonal.eikon、math、image、sketch、rich-text、
   hyperlink、smex、lisp-mode 已随 core 仓分发。
3. **Document 是唯一编辑契约与语义真相**：内容修改走 document 事务；view 只持有光标/
   选区/滚动/折叠等 view state；格式是 codec，mode 只决定能力/命令；显示走 document
   surface。块是一等节点，块内位置是路径。存储就是 document 节点树（`text-buffer` 存纯
   文本，tree document 存 `.md`/`.eikon`）。写路径见
   [document-contract.md](document-contract.md)。
4. **对象是上下文，界面是投影**：目录/文件是对象，标签页、聊天、模式行都是它的展示；
   聊天模型与 GUI 分离。

**开发模型**：不为第三方兼容性付费（破坏性改动直接改调用点、各包同步升版，不留弃用周期/
shim）；不接 CI、不设门禁（`make test`/`smoke`/`test-fast` 是按需探针）；功能按作者工作流
排序；安全边界按可信本地用户（`.eikon` 页面是可执行 Lisp）；删除优先于兼容；验收靠试用。
文档仍须准确、测试仍是探针/可执行文档、关键设计理由仍要成文。

**自修改（SE1）**：`eikonal.selfmod` 用仓库内清单 `dev/self-modification.sexp` 固定不可自
修改边界与 TCB 目标，工具/装载/保存入口按能力拒绝 agent 写入，pending-restart 作为结构
变化的合法回合终态并交给外部 supervisor；能力目录、扩展事务与 `lisp-inspect` 自我模型
复用现有 package/扩展协议。普通人工开发仍按 no-gates；边界/TCB 对 agent 一律不可直接写，
与发起者无关；自动自修改（agent 自发起且无用户请求）本任务不实现。外部 capability
broker/OS 只读部署与独立 supervisor 按作者 2026-12-21 决定不做，列为范围外；当前
工具层拒绝不是任意 `lisp-eval` 的安全边界。
详见 [self-modification.md](self-modification.md)。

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
│ 渲染层  eikonal.clim（CLIM fork）+ SDL3 唯一后端                 │
├──────────────────────────────────────────────────────────────────┤
│ 条件    eikonal.conditions（条件根 + noted-error 策略，无内部依赖）   │
└──────────────────────────────────────────────────────────────────┘

侧翼：
  eikonal.chat / eikonal.chat.harness   聊天模型与可选后端
  eikonal.package + eikonal.api         归档/依赖/安装 + 运行时发现/生命周期 + 公共 API
  eikonal.selfmod                        自修改边界/审计/pending-restart/能力目录/自我模型
  eikonal.theme                         命名 face 与可加载主题
  eikonal.markdown / eikonal.eikon / math / image / sketch  core 内容子系统
  eikonal.rich-text                     核心内容样式系统
  eikonal.math/typesetting/（包 eikonal.math.typesetting）  math 子系统私有的 TeX 数学排版引擎
  eikonal.project                       ASDF 图/文件元数据查询（开发工具，按需加载）
```

依赖方向只有一个：上层依赖下层。`eikonal.editor` 不依赖 `eikonal.package`（包 UI
运行时按需加载）；`eikonal.api` 是公共 facade：依赖 base/document/theme/package，不含
editor/chat，反向不成立。`eikonal.theme` 是 `eikonal.editor.base` 的依赖。
`eikonal.editor` 依赖 `eikonal.chat`，但 `eikonal.editor.base` 不依赖它；真正可选的是
`eikonal.chat.harness`。

### 2.1 分层职责

职责按层：渲染（`eikonal.clim*`，SDL3）；复用（ESA、text-editing、
print-items）；条件（`eikonal.conditions`）；document（`eikonal.document`，节点/位置/范围/
注解/片段/事务/undo，不依赖 CLIM）；存储/协议（`buffer`、`buffer-storage`、`mode`、
`page`、`file-io`）；折叠（`eikonal.fold`，纯 CL）；核心（`eikonal.base`：缓冲区、视图
协议、decorations、模式、钩子、undo、kill ring、对象、文件读写）；宿主 Lisp
（`eikonal.lisp-mode`：`.lisp`/`.asd` 模式、reader、`in-package` 跟踪、eval-defun 边界、
font-lock、缩进）；GUI（`editor.base`/`editor`：document surface、布局、命令表、帮助、
聊天面板、包 UI）；聊天（`chat`/`chat.harness`）；内容子系统（core 仓的 Markdown /
eikon / math / image / sketch）；包/主题/排版（`package`、`api`、`theme`、
`typesetting`(+`.clim`)）；输出（`eikonal.export`：layout → PNG/SVG/
LaTeX、分页、离屏 raster）；数学排版（core `eikonal.math` 的 `typesetting/`：TeX 盒树、
sp 定点几何、SVG）；工具（`eikonal.project`，首次查询才加载）。逐系统依赖边看各 `.asd`
的 `:depends-on` 与 `code/project/model.lisp` 的层表。

### 2.2 Document / mode / codec / view

四个角色不要混：**document** 是内容节点树（文本/对象/块/注解），不存光标、滚动、折叠、
焦点；**mode** 决定 capabilities/命令/键位，不决定 document 类、不拥有第二份正文；
**codec** 负责 Markdown/`.eikon`/纯文本的读写，不定义模型；**view** 负责源码/渲染视图、
框、单元格、padding，不生成补白节点、不写 document。

`.md` / `.eikon` 的差异是 mode + codec，不是节点模型；聊天、编辑区、帮助、包列表都是
同一套模型的 view。

## 3. 核心设计

### 3.1 缓冲区、document 与 surface

- 存储是 document 节点树：`.txt`/scratch 走 `text-buffer`（行级节点 + 增量行索引），
  `.md`/`.eikon` 用 tree document；`eikonal.typesetting` 排盒，
  `document-surface-pane` 负责绘制、光标、选区与命中。默认 scratch 是 eikon 格式
  (`:document`)；`DEFAULT-SCRATCH-MODE` 在 eikon 包登记时给 `eikon-mode`（没有则
  `text-mode`）。
- **两种存储、一种形状**：页面元素 ↔ 节点只有一套映射
  （`code/page/page-codec.lisp`，节点函数在 `page-nodes.lisp`），形状由
  `DOCUMENT-SHAPE` 投影；命令用 `DOCUMENT-MODIFIED-P` / `DOCUMENT-READ-ONLY` /
  `DOCUMENT-SAVE` 等泛函数，不写 `(typep document 'tree-document)`。块只允许
  tree/simple-document，进 text-buffer 由 page codec 拒绝（`DOCUMENT-PAGE-INCOMPATIBLE`）。
  见 [document-model.md](document-model.md) §2.1.1。
- 没有 Cluffer 或 buffer→document adapter；没有独立语法 view/analyzer 层
  （`:view-class` / `:view-maker` / `:analyzer-class` 已删）；line view 只是可读源码回退。
- 几何查询是光标、滚动、命中、选区的同一套坐标：内容行索引
  （`layout-content-lines` / `layout-line-index`）+ 停靠点几何
  （`layout-stop-geometry` / `layout-gap-at-pixel`）。左右移动走
  `document-gap-prev` / `-next`，上下移动按目标列重新命中。光标移动走
  `DOCUMENT-SURFACE-MOVE`（unit + direction）与唯一写入口
  `DOCUMENT-SURFACE-APPLY-CARET`；dired/chats 只注册 `:entry` / `:heading`。

### 3.1.1 标签页与窗格视图

- frame 的 `FRAME-TABS` 是打开页面的稳定表；每一项 `EDITOR-TAB` 只引用页面
  （buffer、tree document 或 builder document），另存非 buffer 页面的 mode / backend /
  read-only。正文、undo、光标不复制进标签。
- 当前标签由**活动编辑窗格的 session** 反查页面得到，不另存一份“当前标签”。标签历史
  （`FRAME-TAB-HISTORY`）单独记最近激活，供 `C-x b` 默认值和关闭后的替换；新标签追加
  表尾，切页不改表顺序。
- 每个 document surface 窗格按 `(pane, tab)` 保存视图快照（caret / selection / scroll /
  font profile）。切标签先存旧页再装新页并恢复快照；分窗里同一页面仍是一份 document、
  多份 session。关标签会摘掉它在所有窗格的显示与快照。
- `FRAME:BUFFERS` 仍是 buffer-only 投影（标签表里的 buffer 页面 + 非标签辅助 buffer）；
  tree/builder 页面不混入类型契约。临时整页（`*Tabs*`、`*Chats*`、dired 等）不是标签，
  标签条在临时页上隐藏、关闭后恢复原标签视图。关掉最后一张标签会创建新的 scratch 页。
- 用户入口是 `C-M-N` new tab、`C-M-W` close tab、`C-TAB` / `C-S-TAB` 轮转、
  `C-x b` switch tab、`C-x C-b` / `M-x list-tabs` 清单、`C-x C-f` 新标签（已有标签则
  切回、不重读）。编辑区顶部的标签条默认始终显示（编辑区可见时，一张标签也显示），
  支持鼠标切换、关闭、中键关闭、新建和溢出入口；`M-x cycle-tab-bar-visibility` 在
  始终显示 / 自动（≥2 张）/ 始终隐藏之间切换。后台 tree 页面由自动保存按标签表遍历；
  聊天仍只随回合发送活动页正文。
  实现见 [tabs.lisp](../code/gui/clim-esa/tabs.lisp)、
  [tab-bar.lisp](../code/gui/clim-esa/tab-bar.lisp)，设计与验证记录见
  [tasks/TB1-tab-system.md](tasks/TB1-tab-system.md)。

### 3.1.2 顶层 app：Chat / Editor

- frame 内恰有两个单例顶层 app 类型：一个 `chat-app`、一个 `editor-app`。两者是
  **可同时显示**的并列功能域，不是互斥视图；`chat-visible-p` / `editor-visible-p` 各自
  独立，只禁止同时为假。没有 `frame-active-app`，键盘焦点仍由 `FOCUS-TARGET` 在两者
  之间选择。
- app 对象拥有自己的 UI 状态与根窗格：Chat 拥有会话、输入草稿、composer、转录 surface、
  AI 状态栏、聊天浮层/提问框与聊天列几何；Editor 拥有标签表/历史、标签条、split rack、
  主编辑窗格/session、额外分窗、详情宿主与 editor info。frame 只保留命令循环、焦点管理器、
  补全、用户提问队列、编辑器 bridge、布局行和窗口几何等共享服务；旧 `FRAME-*` 访问器
  是 app 状态的兼容委托。
- 标签、分窗、聊天会话都是 app 内部对象；隐藏 app 只改可见性，不销毁实例，页面/标签/
  分窗/会话/草稿/根窗格继续留在原 app。帮助、dired、buffer list、`*Chats*` 等仍是辅助
  页，不是第三个 app。
- 实现见 [top-level-apps.lisp](../code/gui/clim-esa/top-level-apps.lisp)，设计与探针记录见
  [tasks/APP1-chat-editor-apps.md](tasks/APP1-chat-editor-apps.md)。

### 3.2 文档对象

| 对象 | 实现 | 编辑方式 |
| :--- | :--- | :--- |
| 文本 | 普通字符 item | 逐字编辑 |
| 富文本 | 字符 + decorations（`:text-style` / `:ink` / `:background-ink` / `:presentation`） | 文字逐字编辑，属性随编辑移动 |
| 图片 | 行内对象，按路径延迟解码，缺 reader/缺图时画占位框 | 整体移动/删除 |
| 公式 | `eikonal.math` 的 `formula`，度量与绘制来自 typesetting | 整体指认；结构编辑有自己的命令 |
| 超链接 | core `eikonal.hyperlink` 的 `hyperlink-object`，渲染成链接色文本 + presentation | 整体指认，`*open-link-function*` / `open-link` follow |

它们都经 CLIM presentation 呈现，可作为命令参数。core 只内置 `:plain-text` /
`:rich-text` / `:foreign` / `:placeholder`；`:math-formula` / `:image` / `:link` 等
kind 由对应子系统加载时登记。

### 3.3 模式与命令

- **major mode**：决定基础命令表、变量默认值与 document 能力；一个缓冲区一个。
- **minor mode**：只叠命令表/钩子，不改 document 能力；可开多个，`DEFINE-GLOBAL-MINOR-MODE`
  对所有缓冲区生效。
- 命令表按「局部 minor → major → global minor → 全局表 → 默认」叠；顺序由 priority 与
  定义序决定，不依赖用户开启顺序。
- 模式切换跑 `<名字>-HOOK`；打开文件按显式 modeline → 目录 `.eikonal-modes` → 精确文件名
  → shebang → 后缀自动选 major mode。
- 模式/扩展/命令都记定义来源（`SOURCE-LOCATION` / `COMMAND-SOURCE`）。`DEFINE-USER-COMMAND`
  产生无 `COM-` 的用户命令，`DEFINE-INTERNAL-COMMAND` 与默认 `DEFINE-COMMAND` 产生不进
  M-x/用户帮助的 `COM-` 内部命令（见 [command-layer.md](command-layer.md)）。

### 3.4 编辑基础设施

- **annotations / decorations**：annotations 是唯一 span 存储（document 位置）；
  decorations 是其 (行/列) 投影，新覆盖旧。框架认识 `:text-style` / `:ink` /
  `:background-ink` / `:presentation`，其余原样携带。
- **undo/redo**：按命令分组，记录 document 事务的逆操作；装饰与对象编辑也进历史。
  decorations 写入口是视图状态，不进撤销历史，但随内容编辑移动并随事务撤销恢复。
- **kill ring**：全局一份，条目是 `document-fragment`（节点 + 注解 + 来源）；纯文本是其
  投影，系统剪贴板只走纯文本。
- **补全**：`COMPLETION-FUNCTIONS` 提供 `(buffer point) -> spec`；base 不认识 UI，GUI 负责
  会话、浮层与循环。
- **搜索/替换**：字面量增量搜索、`M-r` 字面量替换、`M-q` 正则替换。

### 3.5 文件表示

- **纯文本**（UTF-8）：退化 document（text-run + line-break）。
- **Markdown**：`markdown-mode` 的 codec；source 默认（文本缓冲区，字节无损），canonical
  文件走树文档并规范写回。
- **文档页面** `.eikon`（v1）：带页头的 Lisp 形式：

```lisp
(preamble :version 1 :requires ("eikonal.math"))
(document
  "第一行"
  :line
  (math (seq #\x #\= 1)))
```

元素是字符串、`:line`、块与对象；对象写成构造函数名加参数，由 CL `make-load-form` 给出，
构造器须在页面白名单登记。读页面只在白名单内解释，缺 provider / 未登记 / 运行时失败都变
`placeholder-object`，不执行任意代码；写端从内容推导 `requires`。页面算符是字符原子，
没有 relation/infix 分组；`big` 无 body，上下限走
`sub`/`sup`，积分体是 `seq` 兄弟。没有 quoted-list 兼容层，见
[eikon-mode.md](eikon-mode.md)。

### 3.6 聊天

- `eikonal.chat` 管会话、消息、落盘、折叠策略（哪些折、摘要写什么）、Markdown；GUI 管
  窗格、输入框、状态行、命令、画框与命中。
- 折叠机制层是 `eikonal.fold`：`fold-state` 记展开状态，`fold-group-adjacent` 合并相邻
  可折项；不依赖 CLIM、不认识消息。GUI 适配在
  `code/gui/clim-esa/chat/chat-fold-state.lisp`，聊天策略在 `eikonal.chat` 的 `fold.lisp`。
- 每个目录/文件对象是锚点；同一锚点共享会话，工作目录取锚点目录。
- 后端是协议：自带假后端不发请求；`eikonal.chat.harness` 同进程接入 harness，提供
  minimal（问答）或 standard（文件、shell、搜索、技能、plan/goal）两档。
- 随回合带给模型的只有当前页面正文（缓冲区或 `.md`/`.eikon` tree document），且只在与
  盘上内容不同时带。

### 3.7 数学排版

`eikonal.math.typesetting` 逐过程对照 `tex.web`：节点模型、盒打包、可伸缩定界符、
`mlist_to_hlist`、数学间距；几何用 sp 定点整数，输出 TeX 盒树或 SVG。`eikonal.math` 把
公式做成行内对象，用 CLIM 遍历盒树绘制。见 `../code/math/`。

## 4. 包与运行时

核心只带 document surface 与通用命令表；语言/对象类型/上层功能拆成包，核心才能保持小、
可构建、可审计。用户可见单位是 **package**（名字、版本、依赖、归档、安装目录），包装好
后**加载**才注册模式/命令/钩子，这层也由 `eikonal.package` 负责；同一个 `package-desc`
兼作运行时描述符。清单只是元数据，加载仍走 ASDF。写法见 [extending.md](extending.md)
与 package-system.md。

| 词 | 指什么 | 生命周期 |
| :--- | :--- | :--- |
| **package** | 安装/分发单位：归档、版本、依赖、安装目录 | install / delete / upgrade |
| **runtime** | 包激活后注册进镜像的模式、命令、钩子 | load / unload |

语言包是 `eikonal/` 同级 checkout（`../eikonal.<name>/`），或
`../eikonal.knowledge/eikonal.<name>/` 下的子包（`run.sh` 会把 `eikonal.knowledge` 根加进
`EIKONAL_PACKAGE_PATH`），默认不加载；非同级 checkout 的
包放 `~/.eikonal.d/packages/<name>-<version>/`。启动/按需扫描：`EIKONAL_PACKAGE_PATH` 与同级
checkout、安装目录、内置主题 `code/themes/*/`；后扫到的同名包覆盖先扫到的。发现只登记
元数据，`load-package` 才 `asdf:load-system`。`M-x list-packages` / `load-package` /
`unload-package` 是界面入口。`runtime-api-version` 当前 **15**；清单 `:api-version` 大于它
拒绝加载。

- `register-package-lifecycle` 登记 `:initialize` / `:teardown`；`unload-package` 摘模式、
  文件类型、钩子，状态记 `:disabled`（ASDF 代码仍在）。卸载摘掉包登记的命令与按键
  （`retire-package` → `%remove-runtime-command`）；禁用状态落盘
  `~/.eikonal.d/runtime-packages.sexp`，安装/升级/删除后原子刷新 `package-lock.sexp`。
  依赖在安装层解析（`:requires` + 事务），运行时加载器也按 `:requires` 递归加载。
- **边界**：包公开入口是 `eikonal.api`；节点协议可直接依赖 `eikonal.document`；CLIM
  公开 API 可直接用；`eikonal.base` / `eikonal.editor.base` 是内部系统，包不许引用。
  `eikonal.api` 的 `:stable` 只覆盖被两个以上包共用、或 `extending.md` 写到的面（当前
  数字见 `code/api/api-manifest.sexp`）；单包私有符号在 `:internal`，仍导出但不承诺；
  `check-api-surface` 保证没有两个包共用 `:internal` 符号。
包管理器（归档/版本/依赖/安装事务/`selected`/运行时生命周期）与主题层细节见
package-system.md / theme.md；不替代 ASDF、不接管编译。

## 5. 关键决策

关键取舍：document 是唯一内容真相、GUI 只是投影；格式是 codec、mode 是能力；kill ring
存 document-fragment；包用目录 + 清单 + ASDF、包管理器只做分发层；核心只内置宿主 Lisp；
数学排版照 tex.web 移植、数学输入只服务排版；大文件按分节维护、不强行拆。

## 6. 相关文档

- [`../README.md`](../README.md)：运行方式与当前状态
- [document-model.md](document-model.md)：document 模型与迁移
- [extending.md](extending.md)：加语言 / 加对象 / 打包含
- theme.md、package-system.md、mode-system.md、rich-text.md、[chat.md](chat.md)、
  help-system.md：主题 / 包 / 模式 / 装饰 / 聊天 / 帮助
