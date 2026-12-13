# UC1 根基统一：document 对象序列 + cursor 指针 + GUI 投影（设计）

> 状态：**完成（带偏差，2026-12-12：UC0–UC1.7 完成；UC1.8 拆成 UC2，等 FM4 binding；UC1.9 随本任务收口）**。拥有文件：本文件、
> [tasks/README.md](README.md)（只登记）、[../README.md](../README.md)（当前任务段）。
> 实现文件在开窗时按切片补进 §7。第三版按 2026-12-12 评审修订：内容权威源按
> backend 分权（§0.5）、site/cursor 基数（§0.6）、scope 身份（§0.7）、读路径探针
> 与跨仓消费者扫描；方向与切片不变。
>
> **第四版（2026-12-12 CG6/FM4 ownership 评审）**：UC1.6/1.7 改为 CG6 投影运行时的
> **adapter**（damage 队列/repaint/decoration 归 CG6，几何/damage 计算仍归 UC1）；
> UC1.8 改为 FM4 binding 叶子的**状态接入**（binding/context/port 迁移归 FM4，
> CLIM focus API 归 CG6.5）。§0.9 是三份任务页共用的 ownership 表；§7 把
> `focus-*`/`document-surface-*` 分成“拥有”和“只读消费”，不再假装文件不重叠。
>
> **模型口径（用户 2026-12-12 确认）**：
> document 是 Lisp 对象序列/树，存内容与显示内容的真相；cursor（焦点/光标）是
> 指向这些对象的指针，带选区等必要信息，可以在对象间任意跳转；GUI 是两者的投影。
> 这是 eikonal 的根基，必须统一。
>
> **“统一”的含义**：不是把 document、cursor、projection 合成一个对象，而是把
> 三层的边界钉死，并让它们之间只有**一套位置代数、一个 cursor 身份、一个投影
> 协议**。document 不存指针，cursor 不存第二份内容，projection 不写指针。
>
> 本文拥有 UC1 的目标、模型口径、切片、验收与拥有文件。**不拥有**：
> [document-model.md](../document-model.md) 拥有节点/位置规范；
> [focus-model.md](../focus-model.md) 拥有 L0–L3 合同；
> [caret.md](../caret.md) 拥有 caret cell 与移动总函数；
> [model-and-interaction.md](../model-and-interaction.md) 拥有跨主题词汇与所有权；
> [clim-foundation.md](../clim-foundation.md) 拥有 output record/绘制所有权。
> 本文只引用；UC1 的落地合同写进 `model-and-interaction.md`，不另立第二份。

## 0. 模型口径

### 0.1 三层与唯一真相

| 层 | 唯一真相 | 拥有者 | 不是什么 |
| --- | --- | --- | --- |
| document | 有序节点树（`text-run` / `line-break` / `inline-object` / `block` / 表格/公式对象）+ annotations + revision | `eikonal.document` | 不存光标、选区、滚动、焦点、布局、record |
| cursor | `location = (navigable, position, revision)` + `anchor`/`active`/`marks` + `goal` | `eikonal.focus` + document/table/formula 适配器 | 不是裸 Lisp 对象引用；不是 view；不是第二份 document |
| projection | document/cursor → geometry/damage/record/IME/scroll | 每个 view（`document-focus-view`、picker、ask 等） | 不存内容/指针真相；不是第二套排版 |

**document 对 cursor 首先是一个有序对象序列**：`next/prev` 按文档顺序走，块只是
带 children 的对象（所以物理上是树，导航上是序列）。树是结构，序列是 cursor 看到
的视图；两者是同一棵 document，不是两套模型。

**document 是“显示内容的真相”**：它决定有哪些对象、什么属性、什么顺序；它不决定
像素位置。像素位置、行盒、光标矩形、选区矩形、record 都是 projection 的产物。

### 0.2 “指针”的准确含义

cursor 不是 `(aref nodes i)` 这种裸对象引用。节点会被 split/merge/replace，裸引用
会悬空；指针是**稳定地址**：

```text
pointer = location(
  navigable  ; document / table / formula / picker / ask / pane
  position   ; path + offset 的 gap（字符间、对象两侧、容器尾、根尾）
  revision)  ; 位置生成时的 document/view 版本
```

- `position` 指向对象序列里的一个**缝隙**；`navigable-item-at` 把它解析成对象，
  `document-gap-atoms` 给出左右邻居。位置是值，不是活迭代器。
- **可以跳到任何合法位置**：任意对象左/右、任意字符间、块内、表格 cell、公式
  token；`navigable-next/prev`、`navigable-enter`、`navigable-hit-test`、
  `focus-jump` 都是入口；嵌套 scope 由 `navigable-at` 从位置派生。
- **编辑后由 document 映射**：插入/删除改变路径，document 负责把旧位置映射到
  新位置；revision 检测 stale；非法位置 clamp/restore。
- **额外必要信息**：选区 `anchor`/`active`/`marks`、纵向移动的 `goal` 属于
  cursor；软换行边界的 `side`/`affinity` 依赖 layout，属于 projection。
- **对象指针 vs caret 停点**：指针可以命名 block/table/formula 等对象；
  caret 投影按 document 不变量把块路径折到第一个叶子（[caret.md](../caret.md)
  I3），所以“能指向”不等于“能停”。块级焦点/选择由 projection role 表达，
  不新增第二个 caret 位置。

### 0.3 状态所有权表（统一的核心）

| 状态 | 唯一归属 | 说明 |
| --- | --- | --- |
| 节点/children/顺序、属性、annotations、revision | document | 内容真相；编辑事务与撤销也在这层 |
| cursor `id` | cursor | 身份；编辑映射/trace 引用 |
| cursor `location` | cursor | 指针；position 是值 |
| cursor `anchor` / `selection-active-p` | cursor | 选区；mark 是可写代理/兼容视图（§0.6） |
| cursor `marks` | cursor | 多选/问题框；不代替 document 选区 |
| text cursor `goal` | cursor | 纵向移动偏好；按 view 实例，不跨 view |
| binding（kind/cursor/pane/event-target/command-table/generation） | binding | 谁收输入；每帧恰好一个活动 binding |
| insertion stack / operation history | edit context（`site`） | 编辑上下文；不是 cursor/selection 真相；site 基数见 §0.6 |
| `side` / `affinity` | projection | 软换行边界的显示侧；依赖 layout |
| `scroll` / `visible-range` / `preferred-cell` | projection | 每 view 自己存 |
| IME preedit / candidate anchor | projection/input | 依赖投影位置 |
| drag anchor / hover | transient interaction | 手势状态；拖选结束写 cursor，不成为选区真相 |
| geometry / damage | projection | 派生；不存内容/指针 |
| output record / history | display | 派生；record 是重放真相，不是内容真相 |
| OS/port focus | platform | 输入路由；不是 cursor |

这张表是“一个状态只有一个写者”的合同。UC1 的每个切片都在收紧其中一行或几行。

### 0.4 五条总不变量（UC1 本地编号 U1–U5）

> 用 U 编号避免与 [model-and-interaction.md](../model-and-interaction.md) 现有的
> I1–I9 撞号；落地时并入该文的 I10–I14（或替换现有条目），本文不另立第二套 I 编号。

1. **U1 内容唯一（按 backend 分权）**：每个 backend 恰有一个权威源（§0.5）。
   `:TREE`/`:BUFFER` 的权威源是 document/buffer 节点树；`:BUILDER`/chat 的权威源
   是 builder/message list，document 是投影。buffer 文本、markdown blocks、chat
   摊平属性、layout cache、record 都不是第二份内容。
2. **U2 指针唯一**：cursor 的 `location` 是唯一指针状态；不存在第二套 point /
   caret / selection 独立写点；位置表示只有一种（path+offset gap），其它坐标
   （line/column、flat offset、像素）都是投影。子环境 scope 的身份按 §0.7 的
   `navigable=` 比较，不能用 wrapper 的 `EQ`。
3. **U3 投影完整**：每个可定位的 cursor location 在需要时都有 geometry（必要时
   先布局/ensure-visible）；每个命中像素都能回到 cursor location；每次移动产生
   覆盖旧/新几何的 damage；没有命令自己算光标矩形。
4. **U4 跨层禁写**：document 不存 cursor；cursor 不存内容副本；projection 不写
   cursor/location；binding 不写 document。
5. **U5 不新增第二写点**：UC1 完成前，新功能只能扩展现有 cursor/projection
   入口；静态审计卡住第二 cursor/selection/geometry 写点。发现新写点先记账，
   不把它藏进“临时”路径。

### 0.5 内容权威源（按 backend）

| backend / 场景 | 权威源 | document 的角色 | 现有锚点 |
| --- | --- | --- | --- |
| `:BUFFER`（txt/md 源码） | buffer 的 `text-document` 节点（buffer text 是它的序列化） | 就是数据结构本身 | `text-buffer` 继承 `text-document` |
| `:TREE`（.md/.eikon document mode） | document 节点树 | 真相 | `document-session` backend |
| `:BUILDER`（会话/帮助/转录） | builder / message list | 投影（由源摊平成节点） | `chat-session-flat-nodes`、session backend 注释 |
| chat 转录 | `chat-message` list + `chat-message-text` | 投影（消息 → 顶层节点/块） | [message-node-session.lisp](../../code/chat/message-node-session.lisp) |

- “document 是唯一内容真相”只对 `:TREE`（以及 `:BUFFER` 的节点存储）成立；
  builder/chat 的 document 是**投影**，不是源。
- `check-document-content-truth` 必须按 backend 断言：同一 backend 内不得有第二
  权威源；跨 backend 不比较“谁是唯一”。
- 若审计发现同一 backend 内有两份权威源：记录并开单独窗口；M1 的措辞降为
  “audited + 合同落盘”，不写“content unique 已完成”。

### 0.6 site 与 cursor 的基数

- 现状：`text-buffer` 只有一个 buffer 级 site（`%site` + `text-buffer-site`），
  而 cursor 是 session/view 级；两个窗格看同一个 buffer 时 site 只有一个，不能把
  mark/active/goal 投影到“当前 cursor”。
- vendored `marking.lisp` 直接改 mark cursor：`exchange-point-and-mark` 交换
  point/mark 的 `cursor-location`，`mark-object` 对 mark 调
  `move-cursor-to-line`，`pop-mark`/`set-mark` 也按 cursor 写。`edit:mark` 不能
  只是“只读视图”。
- UC0 必须二选一并写进合同：
  1. **per-view site**：pane 挂载时建 site；site 不存 mark/selection/goal，只代理
     某个 cursor；buffer site 只服务 headless。
  2. **GUI 脱离 site**：GUI 命令统一走 session cursor；vendored
     `marking`/`copying` 用显式适配层（把 site 的 point/mark 映射到 cursor），
     buffer site 只做 headless。
- 无论哪条，`document-site` 都必须是“可写代理或 per-view 实体”，不能是只读视图；
  否则 UC1.4 会与 [marking.lisp](../../text-editing/code/marking.lisp) 的
  `rotatef`/`move-cursor-to-line` 冲突。

### 0.7 子环境 scope 的身份与位置代数

- 表格/公式的 navigable 是 wrapper；position 仍是根 document 位置（table 的路径
  以 TABLE-PATH 开头；formula 是 document position + internal）。
  `document-cursor-document` 必须用 `navigable-document` 取根，不能用
  `location-navigable`，否则 `edit:` 方法会把 wrapper 当 document。
- `location=` 目前用 `EQ` 比较 navigable；table/formula provider 每次
  `navigable-at` 都新建 wrapper，所以同一个 cell/token 读两次会 `location=` 为假。
  UC1.2 必须定义 `navigable=`（document eq + kind + path）或缓存 wrapper，并加
  “同一 cell/token 读两次 `location=`”探针。
- `location.revision` 用哪个计数（`document-revision` vs
  `document-edit-epoch`）要写死；layout/record 的失效键不归 location 管。

### 0.8 UC0 决定（2026-12-12，开窗前钉死）

> §0.5/§0.6/§0.7 是后续切片的输入；UC0 把它们从“选项”改成“决定”。
> 实现细节仍可在对应切片调整，方向不再改。

**D-SITE（§0.6 的二选一）：per-view `document-site` + 可写代理。**

- GUI 每个 view（pane/session）在第一次需要 vendored `edit:` 协议时懒建一个
  `eikonal.buffer:document-site`（`edit:site` 子类），绑定该 view 的 session
  cursor；不同 view 不共享。`text-buffer` 的 `text-buffer-site` 只服务
  headless/后台，GUI 不再经它读 caret/mark/goal。
- site 的 `point` 就是这个 cursor（换绑，不复制位置）；`mark` 返回 **mark
  proxy**：它的 `cursor-location` 读写目标 cursor 的 `anchor`，
  `move-cursor-to-line`/`clone-cursor` 走同一位置代数；`mark-active-p` 读写
  cursor 的 `selection-active-p`；`preferred-column` 读写 cursor 的 `goal`；
  `mark-stack` 仍是 site 的 mark ring（存 clone 快照，不是选区真相）。
- 于是 vendored `marking.lisp` 的 `rotatef (cursor-location point)
  (cursor-location mark)`、`mark-object` 的 `move-cursor-to-line mark`、
  `pop-mark` 都不用改；`document-site` 不是只读视图（只读视图会与 marking
  冲突）。**不采用**“GUI 完全绕开 site”的第二条：vendored 协议仍按 site 对象
  收参数，绕开会在命令层长出一层 site→cursor 的隐式映射，反而多一个写点。

**D-SCOPE（§0.7）：`navigable=` + location revision。**

- **已实现（UC1.2）**：纯层 `eikonal.focus:navigable=` 用 `navigable-identity`
  （默认取根 document + kind + summary 的 `:path`；`table-navigable` 显式给
  `(:scope document :table table-path)`）；`location=` 改用 `navigable=` +
  `position=`。wrapper 不缓存；同一 table cell 两次 `location=` 已绿。
  formula 的 identity 由默认 summary `:path` 覆盖（UC1.5 接 math 后补 token 探针）。
- `location.revision` = `navigable-revision`（document/table/formula 都返回
  `document-revision`）。`document-edit-epoch` 只服务 layout/record 的失效键，
  不进 location；layout 键仍含 revision + edit-epoch + width/metrics/
  annotation/fold/line-break，record 按内容/放置键增量复用。
- 探针：`check-pointer-coverage` 的“同一 cell 读两次 `location=`”在 UC1.2
  变绿；formula token 版本在 UC1.5 接 `eikonal.math` 后补。

**D-READONLY：只读是能力，不是位置限制。**

- `navigable-focus-mode` 对 document/buffer 也要读 `document-focus-read-only-p`，
  返回 `:read-only`；`navigable-capabilities` 不变（移动/选择仍可用），编辑拒绝
  留在命令/session 层（`ensure-document-editable`）。
- 探针：`check-pointer-coverage` 的“只读树 mode = :read-only”在 UC1.5 变绿。

**D-BUILDER（§0.5 的 `:BUILDER` 行）：接上生产者，不删行。**

- 审计发现 `:BUILDER` 今天**没有生产者**：`make-read-only-session` 对非 buffer
  一律 `:tree`（`document-editor.lisp:138-151`），builder 的写入拒绝方法存在但
  走不到；于是“chat/help 的 document 是投影”在 session 层看不出来。
- 已实现（UC1.1）：`eikonal.document:document-projection` 泛型（默认 NIL；
  `simple-document` 的 `:projection` 槽）；chat 投影传 `:projection :builder`；
  `make-read-only-session` 按 provenance 选 `:builder`。标记**不是**第二份内容。
- `.md` 的 `:raw`/`:plain`/整文件 `source` 是同 backend 的第二份文本副本
  （`eikonal.markdown`），**不在 UC1 改**：按 §0.5 的规则只记录、单独开窗口；
  M1 的措辞因此保持“audited + 合同落盘”，不写“content unique 已完成”。

**D-PIN：跨仓。**

- consumer 扫描确认唯一跨仓生产消费者是 `eikonal.math` 的 formula navigable
  （实现并注册 focus 协议）；`eikonal.clim` 的 `note-text-input-position` 是它
  自己的 CLIM 协议，不是消费者；harness/knowledge 无命中。
- `make pin` 只记录 eikonal/clim/harness，**不记录 eikonal.math**；UC1.5 的
  “math 改完 `make pin`”要改为在结果里记 math 的 HEAD 与 formula navigable
  探针输出（或先扩 pin 脚本，单独开窗口）。

### 0.9 跨任务 ownership（2026-12-12 与 CG6/FM4 对齐）

| 机制 | 唯一 owner | UC1 的角色 |
| --- | --- | --- |
| document 节点/内容、cursor/selection/goal | **UC1** | 本任务拥有 |
| document 的 layout/geometry/hit-test **实现** | **UC1.6** | 实现 CG6.2 的 projection 方法 |
| damage 队列/repaint、projection 生命周期、decoration 层、interaction target | **CG6** | 只产 region/target；不建队列/层 |
| CLIM 公共 focus 路由 API | **CG6.5** | 只调用；不写 `port-keyboard-input-focus` |
| focus-context 树、binding、active-path、事务 | **FM4** | 只把 cursor/selection/goal 接进叶子 |
| eikonal 的 port 写点迁移 | **FM4**（F4.4/F4.6） | 不认领 `≤3` 数字 |
| binding 里的 cursor/selection/goal 接入 | **UC1.8** | 只接状态，不重建 binding |

**由此改写的切片**：

- **UC1.6**（投影几何 + 命中）= CG6.2 的 adapter：`document-focus-view` 是唯一
  几何实现者；`document-surface-pane` 只转发；不建 CLIM 队列/decoration。
- **UC1.7**（投影 damage）= CG6.1 的 adapter：只产 `cursor-delta`/`damage-between`
  region 并调用 CG6 的 `damage-sheet`；repaint/队列/`SURFACE-REFRESH-EVENT` 删除归
  CG6.1，UC1 不删。
- **UC1.8**（L2 接入）= FM4 binding 叶子的状态接入：binding 机制、context 树、
  port 写点归 FM4；UC1 只保证 cursor/selection/goal 随 binding 恢复。`check-focus-binding`
  由 UC1 新建；`check-focus-port-writes ≤3` 是 FM4 的退出判据，UC1 只读引用。

**文件规则**：`document-focus-view.lisp`、`document-surface-{hit-test,caret}.lisp`
是 UC1 拥有；`document-surface-{repaint,paint}.lisp` 的机制段归 CG6，UC1 只改
adapter 调用点；`focus-pane-manager`/`focus-target`/`gui-events`/`question-focus`/
`isearch`/`smex` 归 FM4，UC1 不改。共享文件同一时间只开一个窗口。

## 1. 现状：三层各自的分叉

### 1.1 document 层

现状**大体成立**：`simple-document` 持节点向量，`text-document`/`tree-document`
是其子类；text-buffer 的正文就是 text-document；chat/table/formula 是节点或
inline object；`.md` 的 source/document 是 mode/codec，不是第二套模型。

但还没有一条“内容唯一”的硬探针把以下事情钉住：

- `buffer-text`、`document-plain-text`、`tree-document-text-index` 都是投影，
  不能被当成第二份存储；
- 内容权威源按 backend 分（§0.5）：`:TREE`/`:BUFFER` 是节点树，`:BUILDER`/chat
  是 builder/message list；document 在后者是投影，不是第二份内容；
- layout cache / record 是派生缓存，但**不是整段随 revision 清空**：layout 的键是
  revision + edit-epoch + width/font/annotation/fold/line-break；record 按内容/放置
  键增量复用（CG5 已是 recorded=1/reused=25），只重录受影响段；
- `document-revision` 是内容变化种子，`document-edit-epoch` 是编辑计数；两者不要
  混成一个“唯一失效代数”；
- annotations/decorations 必须随编辑平移，不能被当成第二份内容；
- 表格 cell、公式对象、聊天 block 的节点身份/顺序必须能从 document 解析；
- 对象 identity（公式/图片/链接）必须只有一个来源。

所以 UC1 的第一片不是“改 document 树”，而是**审计并落合同/探针**：确认没有第二
真相，把“内容唯一”变成可复现断言，而不是口头约定。

### 1.2 cursor 层

这是当前最大的分叉。2026-12-12 的代码事实：

| 状态/入口 | 位置 | 现状 | 分叉点 |
| --- | --- | --- | --- |
| `edit:document-cursor` | [document-cursor.lisp:44](../../code/buffer/storage/document-cursor.lisp#L44) | **UC1.2 已收口**：`focus:text-cursor` 子类；document/position 从 location 派生 | 不再是第二个类 |
| `focus:text-cursor` | [types.lisp:119](../../code/focus/types.lisp#L119) | `location` + `anchor` + `marks`；session 的 view cursor | 文档选区不用它的 anchor/marks |
| `view-state` caret cache | `document-session.lisp` | **UC1.3 已删**：session 创建时即建 live cursor，caret 只读 location | 无第二 store |
| session selection | [document-session.lisp:80](../../code/base/document-session.lisp#L80) | `%selection`（document range） | 与 cursor anchor 两份选区 |
| session mark | [document-session.lisp:87](../../code/base/document-session.lisp#L87) | `%mark`（锚点） | 第三个选区写点 |
| pane mark | [document-surface.lisp:202](../../code/gui/clim-esa/document-surface.lisp#L202) | surface 自己的 mark | 与 session/site 不共享 |
| site mark / active / stack | [site.lisp:70](../../text-editing/code/site.lisp#L70) | buffer/line view 的 mark | 第四个选区写点 |
| goal column | `preferred-column-tracking-mixin`（site） | 纵向移动偏好 | 与 cursor 分离，跨 view 语义不清 |
| 子环境 | table/formula navigable | 已有 scope，但输入路由不统一 | 表格 Tab 走 focus，数学方向键走 `inline-object-move` |
| 单位集 | edit 10 个可用单位 vs focus 4 个 | `:line` 语义不同 | 同一 cursor 模型两套能力 |

直接后果：

- **UC1.3 已收口**：GUI 的 `current-cursor` 返回 session cursor；`edit:point` 只
  服务 headless/后台，`%session-sync-buffer-point` 与 `%caret-cache` 已删，两个
  窗格同 buffer 各有一份 cursor（`check-view-pointer` 8/0）。
- 选区至少有五个写点：site mark、pane mark、`view-state-mark`、
  `view-state-selection`、cursor anchor/marks。文档选区走 pane mark +
  `view-state-selection`；focus 的 anchor/marks 只在 question/picker 用。
- `:line` 在 edit 保留列、在 focus 到行首；parity 只覆盖 4 个单位且跑在纯层
  （GUI 的 WB1 provider 不在内）。
- goal/side 的归属没有写死：goal 在 site，side 在 view state；两边都影响移动，
  但都不是 cursor 的正式状态。

### 1.3 projection 层

| 入口 | 位置 | 现状 | 分叉点 |
| --- | --- | --- | --- |
| focus projection | [projection.lisp](../../code/focus/projection.lisp) | `view-location-geometry`/`damage-between` 只在 tests/probes | GUI 仍用 typesetting 几何 + CLIM record |
| focus hit-test | [types.lisp:341](../../code/focus/types.lisp#L341) | 默认 NIL；GUI 另有 `document-surface-cursor-at-pixel` | 两种命中入口 |
| caret geometry | `document-surface-caret-rect` | GUI 直接算 | 没有走 focus 协议 |
| damage | CLIM record dirty 区 | GUI 直接算 | 没有走 `damage-between` |
| IME | `NOTE-TEXT-INPUT-POSITION` | 读 caret 矩形 | 没有统一的 cursor 投影入口 |
| child hit-test | 表格/公式 | 各自判断 | 不是 `navigable-hit-test` |

投影层的问题不是“没有投影”，而是**投影有两套写法**：一套是 focus 协议的纯层
合同（只在探针里跑），一套是 GUI 的 typesetting/CLIM 实现（生产路径）。这两套
必须合成一条：协议是入口，typesetting/CLIM 是实现。

### 1.4 数字（当前基线，以探针输出为准）

- `check-cursor-writes.py`：28 个 `move-cursor-to-line` 调用点（基线 28；
  GUI 目标 0 直接调用（新建 1 个 goto-line 适配器），总 ≤5）。
- `check-focus-port-writes.py`：13（binding 10 / legacy 1 / OS restore 2）。
- `check-focus-rederive.py`：16（esa-command 8 / completion 4 / fallback 2 /
  framework 1 / legacy 1）。
- `check-document-cursor-parity`：1025/0，覆盖 10 个 edit 单位（UC1.2 重写；
  `:line` 已无差异，`:line-start` 单列）。
- `check-document-navigable`：26/0。
- `make test` 383/0、`test-fast` 414/0、`focus-acceptance` 当前 27 个 SBCL 探针
  + 3 个 python 脚本、`smoke` 22/0（跑前重跑，以输出为准；旧的 23 已过期）。

### 1.5 UC0 静态清单（2026-12-12，HEAD `edeaf116`）

> 口径：只数产品代码（`code/`、`text-editing/`，不含 `dev/probes`、`dev/checks`、
> `code/*/test*`）；`dev/cursor-writes.json`、`dev/cursor-reads.json` 是基线。
> 这一节的数字**不是**“估计”，是脚本/扫描输出；UC1 每片收口时同步。

**写点（caret）**

- `check-cursor-writes.py` 基线 28（18 个文件）：`move-cursor-to-line` 的
  `edit:` 限定调用，allowlist 之外。**它少算**：2 处完全限定
  `eikonal.text.editing:move-cursor-to-line`（`document-surface-command-table.lisp`
  176、`main-surface.lisp` 136）、5 处多值 `setf (view-state-caret ...)` 中的
  caret place、以及不带包前缀的 `view-state-caret` 写。UC1.3 之前要把这三类补进
  脚本（先红后绿），否则 §5 判据 9 的“GUI 0 直接调用”是假绿。
- `(setf view-state-caret)` 8 个生产写点（5 个在 GUI）；其中 6 处不走
  `%session-note-caret`、也就不同步 buffer point：`session-preview-caret`、
  `map-document-sessions` 的 clamp、block link 选择、chat presented block、
  chat follow-bottom、chat old→new state transfer。它们是“读 `edit:point` 的人
  拿到旧位置”的根因（B 级，不是新功能）。
- **已收口（UC1.2）**：`document-cursor` 是 `focus:text-cursor` 的子类，
  `document`/`position` 从 location 派生，没有自己的槽；`edit:point` 与
  `session-focus-cursor` 同类（`make-document-cursor` 是唯一构造入口，setter 折
  canonical）；`clone`/detach/print/cursor-buffer/line/column 在新类上都有方法。
- `(setf document-cursor-position)` 的写点仍在（cursor 原语/编辑映射），但现在只
  改继承的 location。
- **UC1.3 已收口**：`%caret-cache` 槽与 `%session-sync-buffer-point`/
  `%session-sync-focus-cursor` 已删；`make-document-session` 创建时建 live cursor；
  GUI 的 `current-cursor` 返回它，19 个 `gui-caret` 读点全部迁到
  `current-buffer-cursor`；`com-move`（C-a/C-e/M-e/M-a 等）在 document surface
  上移动 session cursor 并走 `document-surface-apply-caret`。
- `session-focus-cursor` 每次读仍重建 location（clamp 越界位置），UC1.4 之后可再
  决定缓存；现在没有第二份 caret。

**写点（selection / mark / goal）**

- `view-state-selection` 18 写 / ~19 读；`view-state-mark` 只有 1 个真实写点
  （undo 快照恢复），基本是死状态；pane `document-surface-mark` 15 写 / 16 读；
  vendored `site` 的 mark/active/mark-stack 另有一套（`marking.lisp` 直接
  `rotatef`/`move-cursor-to-line`）。合计至少四个选区写点。
- goal 今天在**两个地方**：vendored `site` 的 `preferred-column`
  （`site.lisp:11-29` 自动写）和 pane 的 `document-surface-caret-goal`
  （`document-surface-repaint.lisp:411-456`、`content-lines.lisp:660-677`）；
  `focus:cursor`/`text-cursor` 没有 goal 槽。D4 的“goal 归 cursor”未开工。
- `drag-anchor` 2 个写点（press/release），只当手势起点；不成为选区真相。

**读点（`check-cursor-reads.py`，UC0 新增）**

UC1.3 后基线：**55** 个读点（GUI 49），按类别：
  - `gui-caret` **0**：GUI document 命令已全部走 `current-cursor`/
    `current-buffer-cursor`；`--target gui-caret` 通过。
  - `gui-fallback` / `gui-entry` 49：无 surface 的 fallback、列表、行号/列号
    入口与 `set-buffer-caret-line-column` 的后台分支；允许保留，但每条都必须是
    “没有 session 才有意义”的回退（不是第二 caret）。
  - `base-headless` / `buffer-headless` / `cursor-adapter`：通用入口的缺省
    point、buffer 自身定义与 cursor 适配器。
- 危险分叉已消除：两个窗格看同一 buffer 时 `edit:point` 只有一份，但 GUI 不再
  读它；`current-cursor` 返回各自 session 的 live cursor。通用 base 入口
  （completion/fragment/mode-eval）保留 point 缺省，GUI 调用方显式传 cursor。
- `--target gui-caret` 是 UC1.3 的退出判据；`--strict` 只降不升。

**内容（UC0 审计新增）**

- `:BUFFER` / `:TREE` 的正文只有一个写者（节点向量），`buffer-text` /
  `document-plain-text` 每次重算；layout/record 是派生。`make test` 之外没有
  “第二份正文”。
- UC1.1 已收口三处**第二副本 / 失效缺口**（原红基线，现绿）：
  1. `tree-document-text-index` 的键加了 `document-edit-epoch`：命令事务里节点
     已变、revision 未提交时也不再返回旧长度。
  2. `%map-annotations` 对投影文档（text-buffer）直接返回：decorations 是唯一
     存储，`%annotations` 死槽不再复活。
  3. `:BUILDER` 有生产者：chat 投影 document 带 provenance，只读 session 选
     `:builder`；`document-projection` 是分类标记，不是第二份内容。
- 跨仓 `.md`：每个 block 的 `:raw` / `:plain` 与整文件 `source` 是第二份文本
  （`eikonal.markdown/tree.lisp`），`:raw` 在编辑后不更新、保存时可能写回旧文本。
  这是真实的内容保真 bug，但不在 UC1 的仓库/切片里，单独开窗口；M1 措辞降级。
- 低风险、按设计不算第二真相：chat 的 message list vs event log（log 从 message
  重建）、transcript plain-text mirror（派生显示）、rich-text presentation 的
  `%text`（显示缓存）、`%saved-document`（存盘快照）、formula `%box`
  （显示真相，source+box 一起换）、object identity 只在 session 内
  （不序列化，替换节点时复制）。
- 潜在键缺口：pane layout key 只用 annotation 位置、typeset key 还含属性
  （`document-surface-layout.lisp:272-283` vs `engine-document.lisp:289-297`）；
  同位置改属性可能命中旧 pane 缓存。记在 UC1.6/1.7 的风险里，今天是潜在、未复现。

**单位（UC1.2）**

- `document` 的 `navigable-capabilities` 现在是 11 个单位：edit 的 10 个
  （character/word/sentence/paragraph/line/semi-line/line-boundary/buffer/
  semi-buffer/buffer-boundary）+ focus 派生的 `:line-start`；page 显式不支持。
- `:line` 两边都是“下一行同列（列夹到行宽）”；`:line-start` 单独表示旧的行首
  语义。parity 探针覆盖 10 单位 × 方向 × 4 fixture（1025 项，0 失败）。
- 偏差：GUI 的 WB1 词边界 provider parity 还没在 GUI 上下文跑（纯层默认分类绿），
  留 UC1.5；formula token 的 scope 身份探针同样留 UC1.5。

**投影**

- `view-location-geometry` / `view-cursor-at-point` 等 focus 协议**零生产调用**：
  只在 `focus/tests`、`check-focus-protocol`、`check-focus-unification` 里跑；
  GUI 仍用 `document-surface-caret-rect` / `document-surface-cursor-at-pixel` /
  `document-surface-repaint-*`。IME 的 `note-text-input-position` 只有 2 个文档
  光标调用点（`document-surface-paint.lisp:235-241`、`:438`）；`gui-layout.lisp`
  的两个是 ask-form 字段光标，不是 document caret。
- `navigable-hit-test` 没有 GUI 方法（默认 NIL）；命中仍走
  `document-surface-cursor-at-pixel`。
- `document-surface-refresh` 有 110 个生产调用点 / 40 个文件；damage 协议若接入，
  先做等价探针再切，不要一次改 40 个文件。

**依赖 / 消费者**

- `eikonal.focus` 仍是零依赖叶子（`focus.asd:15`，代码里 0 个
  `eikonal.{base,document,buffer,mode,clim,text.editing}:` 引用）；
  `buffer-storage → focus` 无环（反向路径不存在；base 已经同时依赖两者）。
- 跨仓唯一生产消费者是 `eikonal.math`（formula navigable 实现并注册 scope
  provider）；`eikonal.clim` 的 `note-text-input-position` 是它自己的 CLIM 协议；
  harness/knowledge 0 命中。`make pin` 只记 eikonal/clim/harness，**不记
  eikonal.math**（见 §0.8 D-PIN）。

## 2. 目标与非目标

### 目标（硬）

1. **内容唯一（按 backend）**：每个 backend 恰有一个权威源（§0.5）；`:TREE`/
   `:BUFFER` 是 document/buffer 节点树，`:BUILDER`/chat 是 builder/message list，
   document 是投影；layout cache、record、投影文本不是第二份内容。用
   `check-document-content-truth` 按 backend 断言。
2. **指针唯一**：文档 cursor 是 `eikonal.focus:text-cursor`；`edit:document-cursor`
   只做兼容子类，不再是独立状态。GUI 同一 session 上 `current-cursor` 与
   `session-focus-cursor` 是同一个对象；`edit:point` 只做 headless/后台 fallback。
3. **指针可跳转**：任意节点/缝隙/子环境（表格 cell、公式 token、只读输出）都能
   由 cursor 定位、进入、退出、恢复；位置只有 `(navigable, position, revision)`
   一套；line/column、flat offset、像素都是投影。
4. **选区唯一**：cursor 的 `anchor` + `selection-active-p` + `marks` 是唯一选区
   状态；site/pane/view-state 的 mark/selection 全部是投影；goal 归 cursor。
5. **投影完整**：每个 view 实现 `view-location-geometry` / `view-cursor-geometry` /
   `view-cursor-at-point` / `view-ensure-visible` / `view-scroll` /
   `view-preferred-cell` / `damage-between`；GUI 的光标几何、点击命中、IME 锚点、
   caret/selection damage 都走这条入口；覆盖全部 cursor 位置，命中可逆。
6. **子环境单入口**：表格/公式/只读输出的移动、Tab、点击都走
   `navigable-focus-move` / `navigable-hit-test`；`inline-object-move` 只作为
   公式内部实现。
7. **一个焦点绑定**：主编辑焦点是 `eikonal.focus:binding`；`focus-target` 变成
   它的只读投影；port focus 写点收敛到 `activate-binding` + OS restore。
8. **静态棘轮只降不升**：`check-cursor-writes` GUI 0 直接调用（新建 1 个
   goto-line 适配器；总 ≤5，allowlist 在 UC0 写死）、`check-cursor-reads`
   GUI 0 个 caret 读点、`check-focus-port-writes` ≤3、`check-focus-rederive`
   ≤5（framework 1 + fallback 2 + 2 显式入口）。

### 非目标

- 不重写 `document-motion` 的单位语义（DC1 已定；只改适配器和 `:line` 的
  适配器语义）。
- 不改 document 节点树/位置代数（`path+offset` 缝隙、canonical）；内容唯一
  审计若发现重复真相，先开单独窗口。
- 不改表格单元格/公式内部编辑引擎（单元格仍是一个段落；公式内部仍归
  math edit-state）；只统一外层 navigable/focus 路由。
- 不把 CLIM output record 换成自绘；record 仍是显示真相，UC1 只统一 damage
  的**输入**。
- 不做远程/MCP、完整 REPL、in-image 回滚、多用户/协作。
- 不在本任务里做聊天/工具输出的全部只读 focus（只留接口，单独开窗口）。
- 不新增门禁；验收仍按需探针 + 活窗 L3。

### 不变量

- 一个 view/session 恰好一个 live cursor；多窗格各自一个，不共享。
- 光标/选区/滚动/焦点不进 document。
- 位置是值；cursor 有身份；location 是快照；编辑后经 document 映射生成新位置。
- 子环境不写 port focus；只返回 `focus-move`/`focus-state`。
- 旧 API 至少保留一个发布周期；兼容层只能变薄，不能新增第二写点。

## 3. 设计决定

> 下面是规划决定（2026-12-12）。开窗前如无异议按此执行；§6 列了仍可改的
> 命名/顺序，不改方向。

### D1 document 内容权威源（按 backend）

- document 只存节点树、属性/annotations、revision；不存 cursor/selection/
  scroll/focus/layout。内容权威源按 backend 见 §0.5：`:BUILDER`/chat 的 document
  是投影，不是源。
- `buffer` 是 document 的后端（text-buffer 的正文就是 text-document），
  `.md` source/document 是 mode/codec；table/formula 是 document 的节点/子结构；
  chat 是 message list → 顶层节点的投影（§0.5）；都不是第二套内容。
- layout cache、record history、`document-plain-text`/`tree-document-text-index`
  是投影/派生，不能写回；失效按各自键：layout 用
  revision+edit-epoch+width/font/annotation/fold/line-break，record 按内容/放置
  键增量复用，不整段随 revision 清空（CG5 的 recorded=1/reused=25 不能退化）。
- 把三层口径/状态所有权表写进 [model-and-interaction.md](../model-and-interaction.md)，
  本文只做规划；`document-model.md`/`focus-model.md` 引用它，不复制。
- 验收：`check-document-content-truth` 覆盖编辑后投影跟随、layout cache 按自己的
  键失效、annotation 平移、对象 identity、无第二 content store。

### D2 指针 = location + position + revision；`document-cursor` 兼容子类

- `eikonal.buffer:document-cursor` 改为 `eikonal.focus:text-cursor` 的子类；
  删掉 `%position`/`document` 槽，`document-cursor-document` 从
  `(navigable-document (location-navigable (cursor-location cursor)))` 派生
  （表格/公式的 navigable 是 wrapper，position 仍是根 document；见 §0.7），
  `document-cursor-position` 读写 `cursor-location`（detached = location nil）。
- `eikonal.buffer-storage` 的 ASD 增加 `eikonal.focus` 依赖。方向是
  buffer-storage → focus，focus 仍纯层无依赖，不形成环。
- `edit:` 方法继续 specialize 在 `document-cursor` 上（兼容）；`focus:` 方法
  天然可用；新代码用 `focus:text-cursor`。
- `make-document-cursor` 保留；`session-focus-cursor` 改为造
  `document-cursor`（或 `text-cursor` + document navigable），不再造裸
  `text-cursor`。
- 位置只有一种：`(navigable, position, revision)`；line/column、flat offset、
  像素都是投影，不能成为第二 pointer truth。
- 理由：不必改 vendored 的 text-editing 协议，也不必让 focus 依赖 document；
  一个类族、两套方法名，迁移期最短。

### D3 一个 view 一个 live pointer；buffer point 是 headless fallback（**UC1.3 已实现**）

- 每个 session 一个 live cursor（`view-state-focus-cursor`）；cursor 在 session
  绑定 document 时创建（或首次访问时创建并立即存入），不再保留 pre-cursor
  cache；GUI 的 `current-cursor` 对 surface 文档返回 session cursor，不再返回
  `edit:point`。
- `text-buffer` 的 `edit:point` 保留为 buffer 的默认 cursor（headless/后台用），
  **不再由 session caret 同步**；删除 `%session-sync-buffer-point` 与
  `%caret-cache`。所有 view（surface/line view）的命令用 session cursor；只有
  没有 session 的 headless/buffer 操作才用 buffer point。
- 同一 buffer 的两个窗格各有一个 cursor；A→B→A 恢复 cursor 身份和位置，不共享。
- 需要 `edit:point` 的旧代码（completion/indent/fragment-buffer）在 GUI 命令里
  改用 `current-cursor`；非 GUI 继续用 buffer point。静态审计防止新代码把
  `edit:point` 当 GUI caret。
- 明确：这不是“进程级单例光标”；多实例合法，**一个类 + 一个 view 一个实例**
  才是目标。
- 与 §0.6 的 site 决定配套：GUI 不再经 buffer site 读 caret/mark/goal；site 的
  point/mark 只服务 headless 与 vendored 协议适配。

### D4 cursor 状态：selection + goal；side 归 projection

- `eikonal.focus:cursor` 增加 `selection-active-p`（或 `anchor-active-p`）；
  `eikonal.focus:text-cursor` 增加 `goal` 槽；`anchor` 是位置值，`marks` 保留
  给多选/问题框。
- `edit:site` 的 `mark`/`mark-active-p`/`preferred-column`：新增
  `eikonal.buffer:document-site`（`edit:site` 子类），`text-buffer-site` 造它；
  `edit:mark` 返回**可写代理** cursor（location 读写 anchor，不另存状态），或
  按 §0.6 选 per-view site；不能是只读视图。`(setf edit:mark)` 写 anchor；
  `mark-active-p` 读写 cursor 的 active 标志；`mark-stack` 留在 site（Emacs
  mark ring，不是选区真相）；`preferred-column` 读写 cursor goal。
- `view-state-selection` 改成函数：由 cursor anchor+point 派生有序 range；
  `(setf view-state-selection)` 作为兼容 setter，写 anchor/point/active；
  删 `%selection` 槽。
- `view-state-mark` 改为 `cursor-anchor` 的兼容访问器；删 `%mark` 槽。
- pane `document-surface-mark` 改为 session cursor anchor 的兼容访问器；删 pane
  槽。`drag-anchor` 只作为鼠标手势起点，不成为选区真相；拖选结束写 cursor。
- `side`/`affinity` 留在 projection（view state），因为只在软换行边界有意义；
  `goal` 进 cursor，因为它是模型级纵向移动偏好。
- `editor-edit-apply` 的 undo 快照改存 `(anchor active goal)`，恢复时写 cursor；
  不再存 range。
- 理由：选区/goal 是 cursor 的状态（Emacs mark + point + goal），不是 view 的
  独立 range；range 是投影。

### D5 navigable/子环境：位置派生 scope，指针可跳转

- `eikonal.focus:navigable-*` 是唯一容器协议：document、table、formula、picker、
  question、ask form、pane 都是 navigable；cursor 的 `location.navigable` 可以是
  任意 scope。
- `navigable-at` 从位置派生最内层 scope；`navigable-enter/exit` 成对；
  `navigable-document` 回到根 document；`navigable-focus-state/restore` 保存
  子环境状态；`navigable-clamp-position` 处理文档变短。
- **指针可跳转**：任意对象左/右、字符间、块内、表格 cell、公式 token、只读输出；
  `navigable-item-at`/`next/prev`/`enter`/`hit-test`/`focus-jump` 都可达；
  没有“某类对象不能放 cursor”的例外（只读只能拒绝编辑，不拒绝定位）。折叠/隐藏
  位置跳转时按 projection 规则展开或落到可见侧，不因为折叠让位置不可达。
- **语义跳转先解析成 position**：按对象 identity（标题/链接/公式/引用）跳转时，
  先经 document 的 identity→position 解析，再写 cursor；cursor 不存对象引用，
  对象被删除时 clamp/restore。
- 子环境 scope 的身份用 `navigable=`（document eq + kind + path）而不是 `EQ`；
  table/formula wrapper 要缓存或按结构比较，见 §0.7。
- 子环境输入单入口：`document-surface-focus-move` 接管 math/table/read-only；
  `inline-object-move` 降为公式 navigable 的内部实现；点击走
  `navigable-hit-test`。
- 只读 session 在 `navigable-focus-mode`/`capabilities` 里显式反映
  `:read-only`，移动/选择可用、编辑拒绝。
- 理由：DC1/FM2 已证明子环境可以只做 scope 视图；剩下的是入口不唯一。

### D6 projection：协议是入口，typesetting/CLIM 是实现

- 新增 `eikonal.editor.surface:document-focus-view`（GUI 层，每个 pane/session
  一个，缓存；**不放 base**，base 不依赖 typesetting/布局）实现：
  - `view-location-geometry`：位置 → `geometry-rect`（复用
    `document-surface-caret-rect` / typesetting metrics）；
  - `view-cursor-geometry`：cursor → 几何（含 selection rects）；
  - `view-cursor-at-point`：像素 → `text-cursor`（复用
    `document-surface-cursor-at-pixel` / `layout-gap-at-pixel`）；
  - `view-ensure-visible` / `view-scroll` / `view-preferred-cell`：薄适配现有
    滚动/目标列；
  - `navigable-hit-test`：document/table/formula 的像素命中 → `focus-move`；
    这些方法由 GUI 在 `eikonal.editor.surface` 里加到对应 navigable 类上，
    base/纯层只保留无布局的默认 NIL。
- GUI 的 `document-surface-caret-rect` / `document-surface-cursor-at-pixel` /
  click 路径改为调用 `document-focus-view` 的协议方法；旧函数保留为内部实现
  或删除，不能成为第二入口。
- `damage-between` 产出 `(geometry-rect, revision)`；repaint 层把它映射成 CLIM
  region/record 的 dirty 区，record replay 不变。先做等价探针，再切 repaint。
- **投影完整**：每个可定位的 cursor location 在需要时能取得 geometry（必要时先
  布局/ensure-visible）；每个命中像素都能回到 cursor location；selection 有矩形；
  IME 锚点复用 cursor geometry；ensure-visible/scroll 有实现。没有“这个位置没有
  投影”的例外。
- 理由：L3 不能只是 tests 里的合同；要么接进运行路径，要么删掉。UC1 选择接进去。

### D7 单位 parity：一个引擎，一套单位语义

- `:line` 在 focus 和 edit 都表示“下一行同列（列夹到行宽）”，与
  `edit:line`/Emacs C-n 一致；focus 旧的“到行首”改成 `:line-start` 单位。
- `document` 的 `navigable-next/prev` 改成默认方法：把 keyword 映射到 edit
  单位，调 `document-position-move`；删除逐单位手写方法。
- `navigable-capabilities` 返回引擎支持的全部单位：
  `:character :word :line :line-start :semi-line :sentence :paragraph
  :buffer :semi-buffer :line-boundary :buffer-boundary`（page 不支持）。
- parity 探针覆盖全部可用单位 × 方向 × fixture；GUI 上下文额外跑 WB1
  provider 的词边界。
- 理由：同一个 `:line` 两个语义是当前 parity 探针里唯一显式钉住的差异；
  既然要真统一，就把它消掉。

### D8 L2：主编辑焦点进 binding（最后一片，可拆 UC2）

- `focus-target` 改为 `eikonal.focus:binding` 的只读投影：pane/owner/
  command-table 从 active binding 派生；主编辑区的 pane 激活/切换创建/切换
  binding，而不是每次 `focus-target` 重算一套。
- `port-keyboard-input-focus` 写点收敛：`activate-binding`/`deactivate-binding`
  是唯一常规入口；OS focus restore 保留 2 个显式写点并标注。
- modal（isearch/question/smex/help）继续用同一个 binding 栈；`focus-target`
  不再有自己的 owner 栈。
- 理由：L2 是“焦点模型”的最后一块；不并进来，UC1 只能叫“cursor/selection
  统一”，不能叫“焦点模型统一”。如果进度紧张，这一片可拆成 UC2，但最终
  结论必须注明“L2 未统一”。

### D9 迁移与棘轮

- 旧 API 保留一个发布周期；兼容层只读或转发，不新增写点。
- 静态审计只降不升：cursor writes 28 → GUI 0 直接调用（新建 1 个 goto-line
  适配器）/ 总 ≤5；port focus 13 → ≤3；rederive 16 → ≤5。
- 每片先红后绿；新探针进 `dev/probes/`，按依赖进 `make test` 或
  `make focus-acceptance`；不新增门禁。
- 消费者扫描：除 `document-cursor|edit:point|view-state-selection` 与
  `view-state-mark|document-surface-mark` 外，还要扫 `edit:site`、
  `preferred-column`、`navigable-.*:line`、`note-text-input-position`、
  `display-line`/`document-unit-motion`；跨仓 `eikonal.math` 改完 `make pin`。
  命中分「语料 / 生成器 / 测试 / 文档」处理；语料迁移按 AGENTS.md §0.2。

## 4. 切片（每片一个窗口/提交，先红后绿）

**里程碑**（每片仍独立可回滚）：

- **M1（UC0–UC1.4）**：内容按 backend 审计 + 指针唯一 + 选区唯一；到此可以
  诚实地说“可编辑文本路径的 document/cursor 模型是单一真相”（builder/chat 的
  document 是投影，不在此列）。
- **M2（UC1.5–UC1.7）**：指针可跳转 + 投影完整；到此可以诚实地说
  “GUI 是 document/cursor 的投影”。
- **M3（UC1.8–UC1.9）**：L2 binding + 清理；到此才能说“焦点模型统一”。
  M3 可拆 UC2，但最终结论必须注明 L2 是否统一。

### UC0 根基审计与红基线（1–2 天；**完成 2026-12-12**，见 §8）

**做**：

- 写三层口径/状态所有权表（本页 §0.1–§0.7）；开窗前确认。
- 落 §0.5 的 content source matrix、§0.6 的 site/cursor 基数决定、§0.7 的
  scope 身份/位置代数；三者是后续切片的输入，不能留到 UC1.2/1.4 边写边定。
- 新建 `dev/probes/check-document-content-truth.lisp`（红/绿基线，按 backend
  断言，不写“全局唯一 document”）：节点树唯一、buffer/markdown/chat 无第二
  content、layout cache 按自己的键失效、annotation 平移、对象 identity。
- 新建 `dev/probes/check-cursor-single-truth.lisp`（红）：`document-cursor` 是
  `focus:text-cursor`、GUI `current-cursor` 与 `session-focus-cursor` 同一对象、
  `edit:point` 与 session cursor 同类、选区只有一个 anchor、投影/命中走协议。
- 新建 `dev/probes/check-pointer-coverage.lisp`、
  `dev/probes/check-projection-total.lisp` 的骨架（固定 fixture：空/单 run/
  换行/inline object/block/table cell/formula/read-only）；pointer coverage 加
  “同一 table cell/formula token 读两次 `location=` 稳定”。
- 新建 `dev/probes/check-cursor-reads.py`（或扩 `check-cursor-writes.py`）：
  数 `edit:point`/`edit:site`/`preferred-column` 的 caret 读点；现有脚本只数写点。
- 静态清单：所有 cursor/selection/projection 写点**和读点**、所有
  `move-cursor-to-line`/`setf view-state-caret`/`setf edit:point`/`setf mark`
  点；把结果写进本页 §1。
- 消费者扫描：按 §D9 的扩展 grep；确认依赖方向
  `eikonal.buffer-storage` → `eikonal.focus` 无环；text-editing 不改。
- 退出：红基线稳定；不修改产品代码。

### UC1.1 内容权威源收口（1–2 天；**完成 2026-12-12**，见 §8）

**做**：

- 审计 document 节点树/后端/投影：text-buffer、tree-document、chat、table、
  formula、annotations/decorations、text index、layout cache、record；按 §0.5
  的 backend 矩阵确认每个 backend 只有一个权威源。
- 把 `check-document-content-truth` 的断言补全：
  - 编辑后 `buffer-text`/`document-plain-text` 跟随节点，不是反向写；
  - layout cache 在 revision/edit-epoch/width/font/annotation/fold 变化后失效，
    不返回旧盒（不是“只看 revision”）；
  - annotation/decorations 随编辑平移，不丢/不复制；
  - 公式/图片/链接 identity 只有一个来源；
  - 没有第二 content store（`markdown` blocks/chat 摊平属性等）。
- 若审计发现同一 backend 内有两份权威源：只记录并开单独窗口，不在 UC1 里改
  document 代数；M1 的结论写“audited + 合同落盘”，不写“content unique 已完成”。
- 把三层口径/状态所有权表写进 `model-and-interaction.md`；`document-model.md`/
  `focus-model.md` 加引用；U1–U5 并入该文 I10–I14（或替换现有条目）。
- 退出：content truth 探针按 backend 绿；合同落盘；无未记账的第二内容真相。

### UC1.2 指针代数 + 单位 parity（2–3 天；**完成 2026-12-12**，见 §8）

**做**：

- `document-cursor` 继承 `focus:text-cursor`；位置/文档访问器派生；
  `eikonal.buffer-storage` ASD 加 focus；`session-focus-cursor` 造
  `document-cursor`；`edit:make-buffer-point` 兼容。
- 处理 detached/clone/print/`cursor-buffer`/`cursor-line-number` 等方法在新
  类上的语义；`document-cursor-position` 的 setter 折 canonical。
- 通用 document navigable：全单位 capabilities、`:line` 列保留、`:line-start`
  另立、`:page` unsupported；parity 跑纯层/GUI provider。
- 改 ASD 后跑 `make systems` 重生成 [systems.md](../systems.md)（必要时
  `make index` 重生成 [project-index.sexp](../project-index.sexp)）。
- 探针：类身份、`edit:` 单位/编辑方法在新类上仍绿、`focus:navigable-*` 方法
  可用、`check-document-cursor-units`/parity/navigable 全绿；新增“同一 table
  cell/formula token 读两次 `location=`”和 `navigable=`/wrapper 缓存探针。
- 退出：`(typep (edit:point buffer) 'eikonal.focus:text-cursor)`；
  `session-focus-cursor` 与 `edit:point` 同类；无 `NO-APPLICABLE-METHOD`；
  10 个单位 parity 全绿。

### UC1.3 一个 view 一个 live pointer（2 天；**完成 2026-12-12**，见 §8）

**做**：

- GUI `current-cursor` 返回 session cursor；删除
  `%session-sync-buffer-point` 与 `%caret-cache`；把 GUI 命令里读
  `edit:point` 的地方迁到 `current-cursor`；buffer point 只留 headless/后台。
- 处理 completion/indent/fragment-buffer/模式行：显式取 session cursor 或
  buffer fallback；不允许隐式混用。
- 探针：同 session 上 `current-cursor`/`session-focus-cursor` 同一对象；
  两个窗格同一 buffer 各自独立；A→B→A 恢复；后台 buffer 仍可编辑。
- 退出：GUI 0 个 `edit:point` caret 读点（以 UC0 的 `check-cursor-reads.py`
  为准）；pane/multi-frame 探针绿。

### UC1.4 选区 + goal 唯一（3–4 天；**完成 2026-12-12**，见 §8）

**做**：

- 先跑 `marking`/`copying`/`pop-mark`/`exchange-point-and-mark` 的红测试，按 §0.6
  决定 mark 是“可写代理”还是 per-view site；再改 cursor 的
  `selection-active-p`、`text-cursor` 的 `goal`；`document-site` 投影
  mark/active/preferred-column；`view-state-selection`/`view-state-mark`/pane mark
  改成派生访问器；undo 快照改 anchor/active/goal；`editor-edit-apply`/`copying`/
  `marking` 接线。
- 处理 `mark-stack`（保留为 site 的 ring）、`mark-active-p`（映射 active）、
  shift-click、region delete、kill/yank、isearch preview/commit、拖选 drag-anchor。
- 探针：`check-selection-single-truth`（set-mark、region、shift-click、
  mark ring、delete region、kill/yank、undo/redo restore、isearch
  preview/commit、goal 纵向移动）；`check-caret-point`/`check-caret-records`
  不回归。
- 退出：所有 mark/selection/goal 写点只剩 cursor 一处；行为与旧版逐项一致。

### UC1.5 指针可跳转 + 子环境单入口（2–3 天；**完成 2026-12-12**，见 §8）

**做**：

- `check-pointer-coverage` 扩成全 fixture × 全 node type/gap：
  - 文字 run 每个字符间、line-break 两侧、inline object 两侧、block 路径
    （对象可寻址；caret 折叶）、table cell、formula token、根尾；
  - `navigable-item-at` 解析、`navigable-at` scope、`navigable-enter/exit`
    往返、`navigable-document` 回根、`clamp/restore`；
  - 任意位置 `focus-jump`/`session-set-caret` 可达；非法位置 clamp。
- `document-surface-focus-move` 接管 math/table/read-only；
  `inline-object-move` 降为内部；点击走 `navigable-hit-test`；只读状态反映。
- 处理 Tab/Shift-Tab、公式方向键、表格最后一格退出、只读选择、点击落
  cell/token。
- 探针：`check-pointer-coverage`、`check-focus-environment`/
  `check-table-cell-up-down`/`check-formula-navigable`/`check-caret-escape`/
  `check-ask-form` 全绿；新 `check-child-focus-routing`；跨仓 formula navigable
  在 `make pin` 后复跑。
- 退出：任意对象位置可放 cursor；一个入口；数学方向键/表格 Tab/点击逐项
  一致；只读 session 可移动/选择不可编辑；pin 后跨仓探针全绿。

### UC1.6 投影几何 + 命中（2–3 天；CG6.2 adapter；**完成 2026-12-12**，见 §8）

**依赖**：CG6.2 的 projection 泛型先落（约 1 天）；本片不建 CLIM 队列/生命周期。

**做**：

- `eikonal.editor.surface:document-focus-view` +
  `view-location-geometry`/`view-cursor-geometry`/`view-cursor-at-point`；
  实现这些 projection 方法背后的几何函数（revision/layout/content-region/
  caret-region/hit-test/position-region/ensure-visible）；`document-surface-pane`
  上的泛型方法只转发，不在 pane 里存第二套几何。
- `document-focus-view` 是**唯一几何实现者**；`document-surface-pane` 只继承
  `projection-pane-mixin` 并转发，不存第二套 geometry cache/hit-test。
- document/table/formula 的 `navigable-hit-test`（GUI 方法）返回 CG6.4 需要的
  target；本片只做几何/命中，不做 target 分派。
- 处理多 pane/只读/折叠/软换行/表格 cell/公式 token 的几何；缓存随 layout
  revision 失效。IME 只提供 `projection-caret-region`；把
  `note-text-input-position` 迁到 decoration 自动锚点归 CG6.3，本片不改。
- 探针：`check-projection-total`（每个 cursor location 有 geometry；
  geometry→point→cursor 命中可逆；selection rects；caret region；
  ensure-visible）；`check-pointer-coverage`、`check-child-focus-routing`；
  `check-formula-navigable` 由 UC1.5 建，不在本片认领。
- 退出：`check-projection-total` 绿；GUI 0 个第二几何/命中入口；
  `document-surface-pane` 无几何缓存；CLIM 侧零 document 类型。

### UC1.7 投影 damage（2 天；CG6.1 adapter；**完成 2026-12-12**，见 §8）

**依赖**：CG6.1 的唯一 damage 队列（`queue-repaint`/`damage-sheet`）已落。

**做**：

- caret/selection repaint 用 `cursor-delta`/`damage-between` 产 dirty；
  按 CG6 的 API 调 `damage-sheet`（pane 局部 region）；**不自建队列、不改
  `SURFACE-REFRESH-EVENT`、不删 pending**——那些归 CG6.1。
- 处理旧/新 metrics、selection 多矩形、滚动/clip；decoration/IME preedit 的层序
  归 CG6.3，本片不重写 caret 记录。
- 探针：`check-cursor-damage`（本片新建：old/new rect 覆盖、selection 矩形、
  滚动不残留）；`check-repaint-idempotence`、`check-chat-caret-repaint`、
  `check-paint-concurrency` 不回归；`check-caret-records`/`check-caret-roles`
  在本片仍是 existing 不变量（CG6.3 才改写）。
- 退出：无残影/闪烁；damage 面积不升；p95 不劣于当前 + 噪声（不用 2× 兜底）；
  GUI 只有一个 damage 调用入口；没有第二套 repaint 队列。

### UC1.8 L2 接入（3–4 天；FM4 binding 叶子；**拆成 UC2，2026-12-12**）

**依赖**：FM4 F4.1/F4.5 的 context/binding 叶子 + CG6.5 的 focus API。
**不拥有**：binding 机制、focus-context 树、port 写点迁移（均归 FM4）。

**做**：

- 把 UC1 的 cursor/selection/goal 放进 binding 叶子的 `focus-state`，保证
  `focus-plan` 的 from/to 快照能恢复；`focus-target` 的只读投影由 FM4 提供，
  UC1 不改它的 owner 逻辑。
- 处理 A→B→A、OS focus/minimize/restore、多 frame、分窗、临时窗口；只调用
  FM4/CG6.5 的入口，不直接写 `port-keyboard-input-focus`。
- 探针：`check-multi-frame-focus`、`check-focus-protocol`（existing）；
  新 `check-focus-binding`（本片建）；`check-focus-port-writes ≤3` 是 FM4 的
  退出判据，UC1 只读引用，不重复计数。
- 退出：主编辑焦点是 FM4 的 binding 叶子；A→B→A 恢复 cursor/selection/goal；
  没有第二套 binding/port 写点；`check-focus-binding` 绿。

### UC1.9 清理/文档/棘轮（1 天；**完成 2026-12-12**，见 §8）

**做**：

- 删兼容壳/旧入口；更新 `focus-model.md`/`caret.md`/
  `interaction-state.md`/`model-and-interaction.md`/`document-model.md`；把
  §0.4 的 U1–U5 并入 `model-and-interaction.md` 的 I10–I14（或替换现有条目），
  不撞号；更新 queue/README/`CHANGELOG.md`；静态棘轮落新基线；本页 §8 写结果。
- 退出：`make test`/`test-fast`/`focus-acceptance`/`smoke` 全绿；活窗 L3
  矩阵跑完；无新增 style warning。

## 5. 验收判据（硬）

1. **内容唯一（按 backend）**：`check-document-content-truth` 全绿；每个 backend
   恰有一个权威源（§0.5），`:BUILDER`/chat 的 document 是投影；编辑后投影跟随、
   layout cache 按自己的键失效、record 按内容/放置键增量复用、annotation 平移、
   对象 identity、无第二 content store；不把 `document-revision` 写成全局唯一
   失效代数。
2. **指针唯一**：`(typep (edit:point buffer) 'eikonal.focus:text-cursor)`；
   GUI 同 session 的 `current-cursor` 与 `session-focus-cursor` 是同一对象；
   两窗格同一 buffer 的 cursor 不是同一对象；无第二个**独立**文档 cursor 类
   （`document-cursor` 只是兼容子类，不新增状态/语义）；无第二套 point/caret
   写点；子环境 location 用 `navigable=` 比较，同一 cell/token 两次读取稳定。
3. **指针可跳转**：`check-pointer-coverage` 覆盖全部 node type/gap × 方向 ×
   单位；任意位置可定位、进入/退出子环境、jump/restore；非法位置 clamp；
   `navigable-item-at` 能解析到对象；没有“不可放 cursor”的合法位置；同一
   table cell/formula token 两次 `location=` 稳定。
4. **选区唯一**：所有 mark/selection/goal 写点只剩 cursor 的 anchor/active/
   goal；site、pane、view-state 的访问器都是投影；set-mark、shift-click、
   region delete、kill/yank、undo/redo restore、isearch preview/commit、
   纵向 goal 逐项一致。
5. **投影完整（adapter）**：每个可定位的 cursor location 在需要时能取得
   geometry（必要时先布局/ensure-visible）；geometry→point→cursor 命中可逆；
   selection 有矩形；IME 锚点由 `projection-caret-region` 提供；
   ensure-visible/scroll 有实现；GUI 0 个第二几何/命中入口；caret/IME/click/
   damage 走 CG6 的 projection 协议。`note-text-input-position` 的最终调用点迁移
   归 CG6.3，UC1.6 只提供几何，不在本任务里删/改那一处。
6. **单位**：edit 的 10 个可用单位在 focus 全部可用（page 显式 unsupported）；
   `:line` 只有列保留语义，`:line-start` 是 focus 的派生单位、不计入 edit
   parity；parity 覆盖 10 个 edit 单位，纯层 + GUI provider 都绿。
7. **子环境**：表格/公式/只读输出的移动、Tab、点击走同一入口；数学方向键
   不再走 `inline-object-move` 的并行路由；只读 session 可移动/选择、拒绝编辑；
   跨仓 `eikonal.math` 在 `make pin` 后复跑 formula navigable。
8. **L2（接入，不是重造）**：主编辑焦点是 FM4 的 binding 叶子；UC1 的
   cursor/selection/goal 随 `focus-state` 恢复；`focus-target` 的只读投影归 FM4；
   UC1 不引入新的 port 写点。`port focus 写点 ≤3` 是 **FM4 的退出判据**
   （CG6.5 提供 API），UC1 只读引用，不重复认领。
9. **静态**：`check-cursor-writes` GUI 0 直接调用（新建 1 个 goto-line 适配器；
   总 ≤5，allowlist 在 UC0 写死）；`check-cursor-reads` GUI 0 个 `edit:point`/
   `edit:site` caret 读点；`check-focus-rederive` ≤5；直接
   `setf view-state-caret` 只剩 session setter。`check-focus-port-writes` 归
   FM4，UC1 只保证“不新增写点”。
10. **回归/活窗/性能**：`make test` 383/0、`make test-fast` 414/0、
    `make focus-acceptance` 27 个 SBCL 探针 + 3 个 python 脚本、`make smoke`
    22/0；
    `check-caret-point` 18/0、`check-caret-cell-involution` 4/0、
    `check-document-navigable` 26/0、`check-document-cursor-parity` 全绿；
    `check-caret-records` 在 CG6.3 前按旧口径（10/0），CG6.3 后按“content history
    0 条 caret + decoration 层一条”的新口径复跑（由 CG6 拥有，不在 UC1 重写）；
    XWayland + Mutter 活窗 L3 跑左/右/上/下/词/段/Tab/公式/表格/点击/选区/IME/
    失焦恢复；1MB 文档 10k 次移动 p95 不劣于 DC1 基线（噪声内），repaint p95 不升。

## 6. 风险与待决

1. **裸对象指针的诱惑**：不要把 cursor 存成 `(aref nodes i)` 或 node 引用；
   节点会被替换/合并。坚持 `(navigable, position, revision)` + 映射。
2. **位置编辑映射**：把 mark 搬到 cursor 后，undo/redo 的选区恢复、mark ring、
   shift-click、goal 容易回归；UC1.4 必须有逐项对照。
3. **子环境/公式内部**：formula 内部仍是 math edit-state；adapter 只包
   navigable，不把公式树变成 document 树。跨仓 `eikonal.math` 需要 pin 与
   探针。
4. **投影完整/CG6 damage**：把 `damage-between` 接进 CG6 的 repaint 是最大
   风险；可能残影/闪烁/IME 错位。缓解：UC1.6 先做几何等价，UC1.7 只接
   `damage-sheet`，队列/repaint/decoration 由 CG6 拥有；保留旧路径开关到活窗
   L3 通过。不要把 CG6 的队列复制进 eikonal。
5. **多视图 cursor**：一个类多实例，容易把 buffer point 当 session cursor；
   用两窗格同 buffer 探针与静态审计卡住。
6. **text-editing 兼容**：不改 vendored `site` 核心，用 `document-site` 子类
   投影 mark/goal；但 `marking.lisp` 会直接改 mark cursor（§0.6），所以
   `document-site` 必须是可写代理或 per-view site；若必须改 text-editing，单独
   开窗口并跑其全部测试。
7. **性能**：`session-focus-cursor` 每次读都造 location（table/formula 还会造
   wrapper）；统一后调用更多，可能增加分配。UC1.2/1.3 记录 p50/p95，必要时缓存
   location 值和 wrapper。
8. **L2 接入**：OS focus/minimize/restore、多 frame、临时窗口回归风险高；
   binding 机制归 FM4，UC1 只接 cursor/selection/goal。若 FM4 未就绪，UC1.8
   可后置或拆 UC2，但不要让 UC1 自己长出一套 binding。
9. **待决命名/顺序**：
   - `selection-active-p` vs `anchor-active-p`；
   - `:line-start` vs `:line-beginning`（`line-boundary` 已用于行首/尾）；
   - `goal` 进 cursor 若成本过高，是否临时留在 view state（必须标注为投影，
     不能让 edit/focus 各存一份）；
   - UC1.8 是否拆 UC2（建议：先做 UC0–UC1.7，再决定）。
10. **内容权威源**：builder/chat 的 document 是投影；不要为了 U1 把 message list
    改成 document 存储，也不要让探针跨 backend 比较“唯一”（§0.5）。
11. **site 基数/mark 代理**：`exchange-point-and-mark`/`mark-object` 直接改 mark
    cursor；`document-site` 若做成只读视图会与 vendored marking 冲突（§0.6）。
12. **scope 身份**：table/formula wrapper 每次新建，`location=` 用 `EQ` 会误报；
    先定 `navigable=`/缓存，否则 damage/stale 不可信（§0.7）。
13. **record 增量复用**：CG5 的 paragraph reuse 是性能成果；不要用“revision 全量
    失效”把它改回去。
14. **ownership 漂移**：UC1.6/1.7 是 CG6 的 adapter，UC1.8 是 FM4 binding 的
    状态接入；任何一方改边界，必须同步 CG6/FM4 任务页和 tasks/README。共享
    `document-surface-*`/`focus-*` 文件的窗口按序开，不并行。

## 7. 拥有文件

> 开窗时按切片只改需要的文件；下面是预计范围，不是一次全改。

**document/内容审计**

- `code/document/protocol*.lisp`、`simple-document.lisp`、`annotation.lisp`、
  `notify.lisp`（只在审计发现重复真相时改；不改变换位置代数）
- `code/buffer/storage/text-document*.lisp`、`text-buffer*.lisp`（审计/投影，
  不改存储）；`code/file-io/tree-document.lisp`

**纯层/协议**

- `code/focus/types.lisp`、`protocol.lisp`、`transaction.lisp`、
  `projection.lisp`、`manager.lisp`、`picker.lisp`、`packages.lisp`、
  `eikonal.focus.asd`、`tests.lisp`
- `code/buffer/storage/document-cursor.lisp`、`document-cursor-move.lisp`、
  `document-cursor-edit.lisp`、`document-motion.lisp`、`text-buffer.lisp`、
  `eikonal.buffer-storage.asd`、`code/buffer/packages.lisp`

**base/session**

- `code/base/document-session.lisp`、`document-session-edit.lisp`、
  `document-session-undo.lisp`、`document-focus-navigable.lisp`、
  `document-focus-scope.lisp`、`document-focus-table.lisp`、`packages.lisp`、
  `eikonal.base.asd`

**GUI（UC1 拥有几何/光标 adapter）**

- `document-focus-view.lisp`（新，唯一几何/hit-test 实现者）、
  `document-surface-{hit-test,caret,location,motion,paging,layout}.lisp`、
  `document-surface-{command-table,table-navigation,inline-object}.lisp`、
  `surface-packages.lisp`。`document-surface-caret.lisp`：UC1.6 只改几何段；
  UC1.6 收口后绘制段交 CG6.3，交接写进结果，不并行改。
- `document-surface-repaint.lisp`/`document-surface-paint.lisp`：**只改 UC1 的
  adapter 调用点**（产 region、调 `damage-sheet`）；clip/erase/队列/decoration
  机制归 CG6，不在本任务重写。
- `dev/cursor-writes.json` 命中的其余 GUI 文件（当前 18 个文件、28 个点，清单
  以 JSON 为准）：`base/document.lisp`、`base/insert-table.lisp`、
  `base/motion-table.lisp`、`buffer-list.lisp`、`chat/*`、
  `document-unit-motion.lisp`、`eval-repl.lisp`、`files-open.lisp`、`help-*`、
  `isearch-query-replace.lisp`、`kill-ring-view.lisp`、`packages-menu.lisp`、
  `word-motion.lisp`、`code/lisp-mode/indent.lisp`；新增 goto-line 适配器放
  `base/with-current-cursor.lisp`。

**GUI（read-only，FM4 拥有）**

- `focus-target.lisp`、`gui-layout.lisp`、`gui-events.lisp`、
  `focus-pane-manager.lisp`、`focus-modal-manager.lisp`、`ask-form.lisp`、
  `isearch*.lisp`、`question-focus.lisp`、`code/smex/smex.lisp`。
- UC1.8 只通过 FM4 的 binding/context API 和 CG6.5 的 focus API 接入；需要
  hook 时由 FM4 窗口提供，不在本任务直接改这些文件。
- 跨仓：`eikonal.math` 的 formula navigable（按 pin 协调，改完 `make pin`）。

**探针/文档**

- `dev/probes/check-document-content-truth.lisp`、
  `check-cursor-single-truth.lisp`、`check-pointer-coverage.lisp`、
  `check-projection-total.lisp`、`check-cursor-damage.lisp`、
  `check-cursor-reads.py`（新）、`check-child-focus-routing.lisp`、
  `check-focus-binding.lisp`；
  扩展 `check-document-cursor-parity`/`check-document-navigable`/
  `check-caret-*`/`check-focus-*`
- 本文件、[tasks/README.md](README.md)、[../README.md](../README.md)、
  [../model-and-interaction.md](../model-and-interaction.md)、
  [../document-model.md](../document-model.md)、
  [../focus-model.md](../focus-model.md)、[../caret.md](../caret.md)、
  [../interaction-state.md](../interaction-state.md)、
  [../../CHANGELOG.md](../../CHANGELOG.md)

## 8. 结果

> 每片完成后填：改了哪些文件、跑过哪些命令、数字、偏差、遗留。

### UC0 根基审计与红基线（2026-12-12，完成）

**HEAD**：`edeaf116`（工作树另有一处与本任务无关的
`dev/agent-eval/bugfix/run-turn.lisp` 改动，未动）。

**决定**（写进 §0.8，后续切片按此执行）：

- D-SITE：per-view `document-site` + 可写 mark proxy（不选“GUI 完全绕开 site”）。
- D-SCOPE：`navigable=` 用 `navigable-identity`（document EQ + kind + 结构路径）；
  `location.revision` = `navigable-revision` = `document-revision`。
- D-READONLY：只读由 `navigable-focus-mode` 报 `:read-only`，移动/选择仍可用。
- D-PIN：跨仓只涉及 `eikonal.math`；`make pin` 不记录它，UC1.5 用 HEAD + 探针
  输出记账（或另开窗口扩 pin 脚本）。

**新增文件**（全是探针/基线，未改产品代码）：

- `dev/probes/check-document-content-truth.lisp` — 27 项，**27/3 红**。
  绿：`:BUFFER`（buffer 就是 document、buffer-text 同口径、无第二 content 槽、
  annotations 是投影、编辑后正文跟随）、`:TREE`（节点拼正文、text index 按
  revision 重建）、`:BUILDER`（写入被 `DOCUMENT-IMMUTABLE-ERROR` 拒绝、内容不变）、
  layout cache（同键复用、宽度/edit-epoch/annotation 变化都失效、version 单调）、
  annotation 平移、inline object identity、chat 投影函数存在、buffer 投影的
  annotation 没丢。
  红（UC1.1 收口）：命令事务内 `tree-document-text-index` 返回旧长度（只按
  revision 失效）；buffer 编辑后 `%annotations` 死槽复活；`:builder` 没有生产者。
- `dev/probes/check-cursor-single-truth.lisp` — 19 项，**19/13 红**（UC1 基线）。
  绿：text-cursor 存在、session cursor 身份稳定、revision 口径、两 session 各有
  cursor、view-state 有 `%focus-cursor`。红：`document-cursor` 不是 text-cursor
  子类、自带 document 槽、`edit:point` 不是 text-cursor、GUI `current-cursor` 返回
  buffer point、view state 仍有 `%selection`/`%mark`/`%caret-cache`、cursor 没有
  `selection-active-p`/goal、没有 `document-site`、没有 `document-focus-view`、
  `navigable-hit-test` 只有默认方法。
- `dev/probes/check-pointer-coverage.lisp` — 44 项，**44/2 红**。
  fixture：空/单 run/换行/inline object/block/table/只读树；每个 gap 可被
  `navigable-item-at` 解析、前后走、clamp、对象 identity、block 内路径、
  table cell scope 回到根。红：同一 table cell 两次 `location=` 不稳定（§0.7）、
  只读树 `navigable-focus-mode` 仍是 `:caret`。formula fixture 留给 UC1.5。
- `dev/probes/check-projection-total.lisp` — 4 项，**4/3 红**（骨架）。
  `document-focus-view` 不存在；类建好后自动跑“每个 gap 有几何/命中可逆/
  selection 矩形/ensure-visible”矩阵。
- `dev/probes/check-cursor-reads.py` + `dev/cursor-reads.json` — 读点棘轮：
  total 72（GUI 69、`gui-caret` 19）；`--target gui-caret` 现在是红（19），
  `--strict` 基线只降不升。

**静态清单**（写进 §1.5）：caret 写点 8 处（5 GUI，其中 6 处不同步 buffer
point）；selection 至少四个写点（site mark / pane mark / view-state selection /
cursor anchor）；goal 在 site 与 pane 两处、cursor 没有；focus 投影协议零生产
调用；`check-cursor-writes.py` 少算 2 处完全限定调用 + 5 处多值 setf。
依赖：focus 仍是零依赖叶子，`buffer-storage → focus` 无环。消费者：唯一跨仓
生产消费者是 `eikonal.math`；clim 的 `note-text-input-position` 不是消费者。

**跑过的命令 / 数字**：

- `make test` → 383/0（含 API surface 80 项、document/typesetting/focus 套件）。
- `make test-fast` → 全绿，加载+套件 2363 ms（预算 5000 ms）。
- 上面的探针命令（`sbcl --non-interactive --load dev/probes/...`）。
- `python3 dev/probes/check-cursor-reads.py --list/--strict/--target gui-caret`。
- `python3 dev/probes/check-cursor-writes.py --list` → 28；
  `check-focus-port-writes.py` → 13；`check-focus-rederive.py` → 16。
- 未跑：`make smoke`、`make focus-acceptance`、活窗 L3（UC0 不碰产品代码，
  留到切片收口）。

**遗留 / 偏差**：

- `check-cursor-writes.py` 的三类漏计要在 UC1.3 先补成红，再清零；否则
  “GUI 0 直接调用”会假绿。
- `check-document-content-truth` 的 chat 只做接口存在性检查；UC1.1 补“两条消息
  → 节点从 `chat-message-text` 派生”的 runtime 断言（需要 message 构造/append）。
- formula fixture（pointer coverage / projection total）等 UC1.5 接
  `eikonal.math` 后补。
- `check-cursor-reads.py` 的 `gui-fallback` 50 个读点仍要逐条在 UC1.3 标理由，
  现在只按文件分类。
- **跨仓 `.md` 第二份文本**（`:raw`/`:plain`/整文件 `source`，`:raw` 编辑后不更新）
  要单独开 `eikonal.markdown` 窗口；UC1 只记录。M1 结论按 §0.5 写成
  “audited + 合同落盘”，不写“content unique 已完成”，直到那个窗口收口。
- pane layout key 缺 annotation 属性（潜在、未复现）留给 UC1.6/1.7；
  table 编辑按设计丢掉被改 cell 的 annotation（不是 bug）。

### UC1.1 内容权威源收口（2026-12-12，完成）

**改了哪些文件**：

- `code/document/protocol-document.lisp`、`code/document/packages.lisp`、
  `code/document/simple-document.lisp`：新增 `document-projection` 泛型（默认
  NIL）与 `simple-document` 的 `:projection` 槽/构造参数；classification 不是
  内容副本。
- `code/chat/message-node-session.lisp`：chat 投影 document 传
  `:projection :builder`（新建路径；原地同步保留已有 provenance）。
- `code/gui/clim-esa/document-editor.lisp`：`make-read-only-session` 对
  `:builder` 投影选 `:builder` backend，不再“非 buffer 一律 :tree”。
- `code/gui/clim-esa/buffer-switch.lisp`：`:builder` 页面和 `:tree` 一样不能按
  缓冲区关（保持旧行为）。
- `code/file-io/tree-document-text.lisp`：text index 结构加 `epoch`，失效条件
  改为 revision + edit-epoch。
- `code/buffer/storage/text-document-edit.lisp`：`%map-annotations` 对
  `document-annotations-projection-p` 的文档直接返回，不再写死槽。
- `dev/probes/check-document-content-truth.lisp`：补 chat 运行时断言（投影正文
  来自 message list、改投影不回写源）与 provenance 断言，31 项；
  `dev/probes/check-projection-total.lisp` 补“只读 chat session 的 backend 是
  :builder”。
- `documentation/model-and-interaction.md`：新增 §1.1 状态所有权表、§1 指针/投影
  两行、I10–I14（并注明 `caret.md` 的 I10/I11 是本地编号）；`document-model.md`/
  `focus-model.md` 加引用。

**命令 / 数字**：

- `check-document-content-truth` → **31/0 绿**（UC0 是 27/3 红）。
- `check-projection-total` → 5/3 红（另两条仍是 UC1.6 的既有红；builder 检查绿）。
- `make test` → **383/0**；`make test-fast` 仍全绿。
- 未跑：`make smoke`、活窗 L3（数据层 + 一个只读 session 选择；离屏投影探针覆盖
  了 `:builder` backend）。

**偏差 / 遗留**：

- `.md` 的第二份文本（`:raw`/`:plain`/整文件 `source`）仍跨仓未修：M1 结论按
  §0.5 写“audited + 合同落盘”，不写“content unique 已完成”。
- formula/image/link identity 只做了静态审计（formula identity 单源、节点替换
  复制；image/link 的 identity 在各自对象），runtime 探针等 UC1.5 接
  `eikonal.math`/GUI 对象后补。
- pane layout key 缺 annotation 属性仍是潜在键缺口（未复现），留给 UC1.6/1.7。
- `document-projection` 目前只有 chat 标 `:builder`；help/info 页面仍是 `:tree`
  源文档，不强行标投影。

### UC1.2 指针代数 + 单位 parity（2026-12-12，完成）

**改了哪些文件**：

- `code/focus/protocol.lisp`：`unit` 增加 `:line-start`/`:semi-line`/
  `:line-boundary`/`:buffer`/`:semi-buffer`/`:buffer-boundary`；新增
  `navigable-identity` 泛型与 `navigable=`（结构比较，路径用 `equalp`）。
- `code/focus/types.lisp`：`location=` 改用 `navigable=` + `position=`（位置是
  分别构造的值，`EQUAL` 对 struct 是 EQ）。
- `code/focus/packages.lisp`：导出 `navigable=`/`navigable-identity`；
  `dev/focus-exports.txt` 基线 341→343（有意新增协议，不是泄漏）。
- `code/base/document-focus-navigable.lisp`：document 的 navigable 移到单入口
  `%document-focus-edit-unit` + `navigable-next/prev (unit t)`；capabilities 11
  个单位；`:line` 列保留，`:line-start` 另立；page 不支持。
- `code/base/document-focus-table.lisp`：table scope 的 `navigable-identity`
  = 根 document + :table + table-path。
- `code/base/document-session.lisp`：`session-focus-cursor` 造
  `document-cursor`（不再是裸 `text-cursor`）。
- `code/buffer/storage/document-cursor.lisp`：类改为
  `eikonal.focus:text-cursor` 子类；删 document/%position 槽；
  `document-cursor-document` 经 `navigable-document` 派生；position setter 折
  canonical；detach/clone/print/cursor-buffer/line/column 适配新类。
- `code/buffer/storage/eikonal.buffer-storage.asd`：加 `eikonal.focus` 依赖
  （focus 仍是零依赖叶子，无环）；`make systems`/`make index` 重生成
  `documentation/systems.md`、`project-index.sexp`。
- `code/base/packages.lisp`：导入 `document-position-move`。
- `dev/probes/check-document-cursor-parity.lisp`：重写为 10 个单位 × 方向 ×
  4 fixture，`:line` 无差异，`:line-start` 单列派生检查。

**命令 / 数字**：

- `check-document-cursor-parity` → **1025/0**（旧版只覆盖 4 单位且允许 line 差异）。
- `check-document-cursor-units` → 546/0；`check-document-navigable` → 26/0。
- `check-cursor-single-truth` → 20/9 红（类身份 6 项转绿 + 新增 tree cursor
  可打印/取行号；余下是 UC1.3/1.4/1.6）。
- `check-pointer-coverage` → 44/1 红（table `location=` 转绿；只剩只读 mode）。
- `check-cursor-motion` → 53/0（一次 `Unsafe concurrent operations` 瞬态，
  重跑干净；同 AGENTS 记录的 TrueType metrics 并发 flake）；`check-caret-*`
  全绿；`check-focus-protocol` 23/0、`check-focus-manager` 33/0、
  `check-focus-unification` 33/0；content-truth 31/0。
- `make test` 383/0；`make test-fast` 全绿（2377 ms）；`EIKONAL_RUN=0 ./run.sh`
  构建 EXIT=0（warning 仍只来自 harness 重复定义）；`make systems`/`make index`
  已重生成。

**偏差 / 遗留**：

- GUI WB1 词边界 provider 的 parity 还没在 GUI 上下文跑（纯层默认分类已绿），
  UC1.5 补。
- formula token 的 scope 身份靠默认 `navigable-identity` 的 summary 路径；
  `eikonal.math` 的显式 method/探针留 UC1.5（跨仓 + pin 记账）。
- `navigable-focus-mode` 只读仍报 `:caret`（UC1.5 的 D-READONLY）。
- `session-focus-cursor` 每次读仍重建 location；UC1.3 处理一个 view 一个 live
  pointer 时再决定缓存。

### UC1.3 一个 view 一个 live pointer（2026-12-12，完成）

**改了哪些文件**：

- `code/base/document-session.lisp`：删 `%caret-cache` 槽；`view-state-caret`
  读/写只走 live cursor 的 location；`make-view-state` 不再收 `:caret`；
  `make-document-session` 创建时调用 `session-focus-cursor` 建好 cursor；
  `session-focus-cursor` 只 clamp 越界位置并重建 location。
- `code/base/document-session-edit.lisp`：删 `%session-sync-buffer-point` 与
  `%session-sync-focus-cursor` 的调用/定义；`%session-note-caret` 只写 cursor。
- `code/gui/clim-esa/base/with-current-cursor.lisp`：`current-cursor` 返回 session
  cursor（无 session 才回 point）；新增 `current-buffer-cursor`；
  `current-line-number/column` 跟随 cursor。
- `code/gui/clim-esa/base/motion-table.lisp`：`com-move` 在 document surface 上
  移动 session cursor，再走 `document-surface-apply-caret`（C-a/C-e/M-e/M-a 等
  不再读 buffer point；line view/后台仍走 point）。
- `code/gui/clim-esa/{comment-commands,lisp-indent-command,completion-hooks,
  completion-request,completion,isearch,isearch-query-replace,eval-commands,
  eval-commands-batch,help}.lisp`：GUI 读写光标改用 `current-cursor`/
  `current-buffer-cursor`。
- `code/gui/clim-esa/{document-surface-caret,document-surface-command-table,
  document-editor-commands,chat/chat-input-edit}.lisp`：删 buffer point 同步。
- `code/base/{completion,completion-sources,fragment-buffer}.lisp`、
  `code/mode/mode-eval.lisp`：通用入口加可选 cursor 参数；缺省 point 只服务
  headless/后台，GUI 调用方显式传 session cursor。
- `dev/probes/check-caret-point.lisp`：契约改为 caret == session cursor；负控制
  改为“直接挪 point 不影响 GUI caret”。
- `dev/probes/check-view-pointer.lisp`（新）：同 buffer 两窗格两个 cursor、
  A→B→A、后台 buffer 编辑 8/0。
- `dev/probes/check-cursor-reads.py`/`dev/cursor-reads.json`：分类更细
  （`gui-caret`/`gui-fallback`/`headless`），基线 72→55，`gui-caret` 19→0。
- `dev/probes/check-cursor-motion.lisp`：M-e/M-a 改按 caret 比较（不再读 point）。

**命令 / 数字**：

- `check-cursor-reads --target gui-caret` → **0**（`--strict` 也通过；基线
  `total 55 / gui 49 / gui-caret 0`）。
- `check-view-pointer` 8/0；`check-caret-point` 17/0（静态 surface 直写 0）；
  `check-cursor-motion` 53/0；`check-caret-escape/spelling/involution` 全绿；
  `check-dormant-caret` 7/0、`check-split-pane-focus` 24/0、
  `check-multi-frame-focus` 10/0、`check-external-document-map` 2/0；
  completion/command/isearch/table/smex 探针全绿；content-truth 31/0；
  `check-cursor-single-truth` 20/7（GUI same-object 已绿；余 UC1.4/1.6）。
- `make test` 383/0；`make test-fast` 全绿（2380 ms）；`EIKONAL_RUN=0 ./run.sh`
  构建 EXIT=0（warning 仍只来自 harness 重复定义）。

**偏差 / 遗留**：

- 选区仍走 pane mark + `view-state-selection`（UC1.4）；`com-move` 移动后
  `document-surface-apply-caret` 会按现有 mark 更新选区，和旧命令语义一致。
- `com-move-display-line`（M-x 的 display-line 移动）仍用 site point：GUI 方向键
  已绑 surface 命令，这条留到 UC1.4 的 site 收敛一起处理。
- `buffer point` 仍是 headless 编辑入口（yank/表格/line view 的旧命令树）；
  UC1.4 统一 mark/site 时再审计。
- 未跑：`make smoke`、真实窗口 L3 按键矩阵（离屏 frame + 命令/焦点探针覆盖）。
- `run-turn.lisp` 的未提交 EM1 eval 改动（`EM1_READ_MAX_BYTES`，08:44 遗留）按
  用户要求随本次提交一起入库，不属于 UC1 逻辑。

### UC1.4 选区 + goal 唯一（2026-12-12，完成）

**改了哪些文件**：

- `code/focus/types.lisp`：`cursor` 加 `selection-active-p`（`cursor-selection-active-p`
  + `selection-active-p` 别名）；`text-cursor` 加 `goal`（`cursor-goal`/
  `text-cursor-goal`）；`cursor-select` 设锚点即活动选区；`copy-cursor` 带走
  selection-active-p 与 goal。
- `code/base/document-session.lisp`：`document-view-state` 删 `%selection`/`%mark`；
  `view-state-selection`/`view-state-mark` 变成 cursor 的派生访问器；`view-state-caret`
  setter 在独立 view state 上懒建 detached cursor（UC1.5 用它修公式 headless）。
- `code/buffer/storage/document-site.lisp`（新）：`document-site` + 可写 mark 代理
  `document-mark-cursor`；point 是 live cursor，mark 读写 anchor，`mark-active-p`
  读写 selection-active-p，`preferred-column` 读写 goal，mark ring 存 clone 快照。
- `code/buffer/storage/text-buffer.lisp`、`eikonal.buffer-storage.asd`：buffer 主 site
  与 per-session site 都走 `document-site`。
- `code/gui/clim-esa/document-surface{,-caret}.lisp`：删 pane mark 槽；mark/goal 都是
  session cursor 的投影；set-caret 从 anchor 派生选区；块/链接/聊天选区 setter 先写
  caret 再写 selection。
- `code/gui/clim-esa/editor-edit-apply.lisp`：编辑后映射 anchor/active/goal，不再映射
  range + mark 两份。
- `dev/probes/check-selection-single-truth.lisp`（新）。

**命令 / 数字**：

- `check-selection-single-truth` → **40/0**；`check-caret-point` 17/0、
  `check-caret-records` 10/0、`check-view-pointer` 8/0、`check-caret-cell-involution`
  4/0、`check-caret-escape/spelling`、`check-dormant-caret` 7/0、
  `check-split-pane-focus` 24/0、`check-document-undo-live` 7/0、
  `check-chat-caret-repaint` 14/0 全绿；`make test` 383/0。

**偏差 / 遗留**：

- 选区 setter 以 caret 为活动端；多个结构缝隙可落到同一屏幕矩形，投影探针按几何比较。
- `run-turn.lisp` 的旧 EM1 改动不属于本任务。

### UC1.5 指针可跳转 + 子环境单入口（2026-12-12，完成）

**改了哪些文件**：

- `code/base/document-focus-navigable.lisp`：`navigable-focus-mode` 读
  `document-focus-read-only-p`，只读页报 `:read-only`（移动/选择仍可用）。
- `code/base/document-session.lisp`：独立 view state 第一次写 caret 时懒建 detached
  cursor（位置仍是值），修好 UC1.3 之后失效的公式 headless 测试。
- `code/gui/clim-esa/document-surface-inline-object.lisp`：公式方向键先走
  `document-surface-focus-move` + `navigable-focus-move (:token)`；
  `inline-object-move` 降为内部/进入退出实现。
- `dev/probes/check-pointer-coverage.lisp`：从 44 项扩到 **73 项**（全 fixture 的
  gap、session-set-caret、clamp、根尾、table enter/exit/身份、只读 table、formula
  token 身份/退出）。
- `dev/probes/check-child-focus-routing.lisp`（新）：表格 Tab/Shift-Tab、公式
  `:token`、只读移动/选择/拒绝编辑。

**命令 / 数字**：

- `check-pointer-coverage` → **73/0**；`check-child-focus-routing` → **16/0**；
  跨仓 `eikonal.math` 的 `check-formula-navigable` → **12/0**（UC1.3 之后曾因
  view state 没有 cursor 直接报错）；`check-table-cell-up-down`/`check-ask-form`/
  `check-caret-escape` 全绿；`make test` 383/0。

**偏差 / 遗留**：

- 点击仍走 `document-surface-cursor-at-pixel`；`navigable-hit-test` 的 GUI 方法在
  UC1.6 接上（本片先完成键盘/scope 单入口）。
- `eikonal.math` 的 HEAD 与 formula navigable 输出记在本节；`make pin` 仍不记录 math
  （见 §0.8 D-PIN）。

### UC1.6 投影几何 + 命中（2026-12-12，完成）

**改了哪些文件**：

- `code/gui/clim-esa/document-focus-view.lisp`（新）：`document-focus-view` 实现
  focus 的 `view-location-geometry`/`view-cursor-geometry`/`view-cursor-at-point`/
  `view-rect->cursor`/`view-ensure-visible`/`view-scroll`/`view-preferred-cell`；
  位置→几何只走 `document-surface-caret-pixels` + `caret-cell`/blank width；
  selection 矩形走 `%document-surface-selection-change-rects`。同时实现 CLIM
  `projection-*` 转发（revision/layout/caret-region/draw/hit-test/position-region/
  ensure-visible）与 document/table 的 `navigable-hit-test` GUI 方法。
- `code/gui/clim-esa/document-surface.lisp`：`document-surface-pane` 继承
  `eikonal.clim:projection-pane-mixin`，加 `focus-view` 缓存槽（缓存 view 对象，
  不存几何）。
- `code/gui/clim-esa/surface-packages.lisp`：导出 `document-focus-view`、
  `document-surface-focus-view`、`document-surface-pane-focus-view`。
- `code/gui/clim-esa/eikonal.editor.asd`：加载 `document-focus-view`。
- `dev/probes/check-projection-total.lisp`：命中可逆改为比较几何（结构缝隙可落到
  同一屏幕矩形）；`check-cursor-single-truth` 的投影两项转绿。

**命令 / 数字**：

- `check-projection-total` → **7/0**；`check-cursor-single-truth` → **20/0**；
  `check-caret-point` 17/0、`check-caret-records` 10/0、
  `check-caret-cell-involution` 4/0、`check-view-pointer` 8/0、
  `check-clim-projection` 18/0、`check-repaint-idempotence` 6/0、
  `check-paint-concurrency` 6/0、`check-chat-caret-repaint` 14/0；
  `make test` 383/0、`make smoke` 22/0。

**偏差 / 遗留**：

- `view-cursor-at-point` 先走 layout hit；嵌套表格 cell 的 y 归属不可靠时回退到按
  几何扫描（普通文本仍是 O(1)）。
- formula scope 的 `navigable-hit-test` 方法未在 editor 包定义（math 跨仓、包加载
  方向相反）；点击公式由根 document 的命中 + `navigable-at` 解析。
- IME 的 `note-text-input-position` 迁 decoration 归 CG6.3，本片只提供
  `projection-caret-region`。
- 未做活窗 L3；只有离屏 frame + 探针。

### UC1.7 投影 damage（2026-12-12，完成）

**改了哪些文件**：

- `code/gui/clim-esa/document-surface-repaint.lisp`：
  - `document-surface-caret-rect` 改为 `VIEW-LOCATION-GEOMETRY` 的薄包装（几何只有一个
    实现者）；
  - caret 移动的 dirty 由 `make-cursor-delta-between` + `damage-between` 产，选区变化
    仍按旧/新位置之间的 span 精确算；统一交给 CG6 的 `document-surface-repaint-rect`
    → `damage-sheet`；
  - 删除自建 erase/clip 的旧机制（CG6.6 已把擦底/裁剪收进 CLIM damage 队列）。
- `code/gui/clim-esa/document-focus-view.lisp`：新增 damage geometry → pane region
  的转换（caret 2px 余量，selection 0）。
- `dev/probes/check-cursor-damage.lisp`（新）：old/new caret 覆盖、selection 角色、
  滚动前后矩形覆盖、incremental caret 路径。

**命令 / 数字**：

- `check-cursor-damage` → **11/0**；`check-repaint-idempotence` 6/0、
  `check-paint-concurrency` 6/0、`check-chat-caret-repaint` 14/0、
  `check-caret-records` 10/0、`check-caret-point` 17/0；
  `make test` 383/0、`make smoke` 22/0。

**偏差 / 遗留**：

- GUI 的 damage 入口仍是 `document-surface-repaint-rect`（统一调 CG6
  `damage-sheet`），没有第二套队列；旧 `SURFACE-REFRESH-EVENT` 已在 CG6.6 删除。
- 像素级残影/闪烁未在活窗 L3 验证，只有离屏几何/探针。
- `check-caret-records`/`check-caret-roles` 仍是内容 history 口径；caret/selection
  迁 CLIM decoration 归 CG6.3（UC1.6 之后），本任务不改写。

### UC1.8 L2 接入：拆成 UC2（2026-12-12）

FM4 已到 F4.6（context/path/scope/modal/policy/queue 完成；F4.7 迁移/L3 未完成），
binding 叶子与 CG6.5 focus API 已可用。按 §4 的备选把 UC1.8 拆成 **UC2**：
等 F4.7 收口后只把 cursor/selection/goal 接进 `focus-state`，不重建 binding/port。
本任务不新增 binding/port 写点；`check-focus-port-writes` 已由 FM4 降到 0。

### UC1.9 清理/文档/棘轮（2026-12-12，完成）

- 结果写进本页 §8、[tasks/README.md](README.md)、[../README.md](../README.md)、
  [../../CHANGELOG.md](../../CHANGELOG.md)；`model-and-interaction.md` 的 I10–I14/§1.1
  在 UC1.1 已落，本片只补 UC1.4–1.7 的投影/damage 口径引用。
- 新探针：`check-selection-single-truth`（40）、`check-child-focus-routing`（16）、
  `check-cursor-damage`（11）；扩 `check-pointer-coverage`（73）、
  `check-projection-total`（7）。不新增门禁，`make focus-acceptance` 目标未扩。
- 未做：caret/selection 迁 CLIM decoration（CG6.3）、formula `navigable-hit-test`
  跨仓方法、UC2/L2、活窗 L3 矩阵。最终结论：document/cursor/selection/projection
  在可编辑文本路径上统一；**L2 焦点绑定未统一**（UC2）。

## 9. 相关

- 前序：[DC1 document cursor 纯层运动（batch10）](../archive/2026-12-archive-batch10.tar.gz)
- 模型词汇/所有权：[model-and-interaction.md](../model-and-interaction.md)
- document 节点/位置：[document-model.md](../document-model.md)
- 焦点合同：[focus-model.md](../focus-model.md)
- 光标/caret：[caret.md](../caret.md)
- 焦点/Esc/owner：[interaction-state.md](../interaction-state.md)
- 显示/记录：[clim-foundation.md](../clim-foundation.md)
- CG6 投影运行时（UC1.6/1.7 的机制 owner）：
  [2026-12-12-CG6-clim-projection-runtime.md](2026-12-12-CG6-clim-projection-runtime.md)
- FM4 焦点上下文图（UC1.8 的 binding owner）：
  [2026-12-12-FM4-focus-context-graph.md](2026-12-12-FM4-focus-context-graph.md)
- 任务规则：[tasks/README.md](README.md)
- 不设门禁：[no-gates.md](../no-gates.md)
