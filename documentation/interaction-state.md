# 交互状态：焦点、光标、临时窗口

> 状态：current；最后核对：2026-12-21。Esc 收口到 `COM-FOCUS-ESCAPE`；owner 栈已删除（overlay owner 从
> UI flags 派生、modal stack 从 active path 派生）；光标移动收口到
> `DOCUMENT-SURFACE-APPLY-CARET` / `SESSION-SET-CARET`。相关：
> [caret.md](caret.md)、[focus-model.md](focus-model.md)、
> [model-and-interaction.md](model-and-interaction.md)、[tables.md](tables.md)、
> [math-mode.md](math-mode.md)、[chat.md](chat.md) §3。
>
> **职责边界**：本文拥有 Esc 优先级、owner 的当前派生/接线、临时窗口/帮助/覆盖层
> 的开关与还原，以及 `FOCUS-TARGET` 的语义焦点解析。**通用指针模型**
> （navigable/cursor/binding/projection、`eikonal.focus` 协议、OS/frame 焦点、
> 事件路由、IME、damage）归 [focus-model.md](focus-model.md)。

## 0. 一句话

**焦点、光标、临时窗口各只能有一个真相；Esc 只处理栈顶那一层。**

## 1. 当前实现

- `focus-target.lisp` 的 `FOCUS-TARGET` 一次算出 KIND / PANE / PRESENT-PANE /
  COMMAND-TABLE / CARET-PANE / BUFFER / OWNER，其它访问器从它派生。OWNER 取
  `:EDITOR` / `:CHAT-INPUT` / `:CHAT-TRANSCRIPT` / `:TEMPORARY` / `:HELP` /
  `:COMPLETION`；focus manager path 显式声明时优先（普通窗格是 `:PANE`，按焦点
  种类还原），否则由覆盖层 UI flags/焦点种类派生；`COM-FOCUS-ESCAPE` 只按它分派，
  包级 handler 可在内置分派前拦截（§4）。
- 光标位置是 session view-state 的 caret，pane 侧 `CARET-PRESENTATION` 只存软换行
  侧/前缀；`%SESSION-NOTE-CARET` 负责 undo/redo、编辑后夹取、session 切换、GUI 的
  选区/恢复/编辑/行移动，以及焦点切回编辑区时的 surface caret 对齐。**位置只有
  一个拼法**（`CANONICAL-DOCUMENT-POSITION`）；side 负责软换行/行边界的格选择。
  **移动走光标格**：`EIKONAL.TYPESETTING:CARET-CELL`（position + side）是左右/上下
  唯一交换对象（详见 [caret.md](caret.md)）。
- GUI 移动命令收一层到 `DOCUMENT-SURFACE-APPLY-CARET`（位置/侧/goal/选区/滚动/
  局部重画），方向键、C-a/C-e、词/段、表格、dired/chats 只提供 unit handler。仍
  直接写 view-state 的只有分窗 clone、只读 tree session、点击/翻页/跳转和聊天转录
  这类自带整块刷新语义的路径；`dev/probes/check-cursor-writes.py` 检查导航文件为 0。

## 2. 布局状态机与 frame 焦点

### 2.1 聊天面板的布局状态机

面板由 4 个量描述：聊天列可见、编辑区可见、输入卡片展开/收起、焦点归谁。唯一
写入口 `CHAT-LAYOUT-INTENT`
（`code/gui/clim-esa/chat/chat-layout-state.lisp`）：

| 意图 | 谁按 | 聊天列 | 编辑区 | 卡片 | 焦点 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `:TYPE` | 点输入框/展开卡片留白、`C-M-R`、目标编辑、`M-x` | 放回 | 不动 | 展开 | 输入框 |
| `:TO-CHAT` | `M-左`、`M-上`（编辑区） | 放回 | 不动 | 不动 | 能收字那个（收着给对话区） |
| `:TO-TRANSCRIPT` | `C-c C-p`、`Shift-Tab`、`M-上`（输入框） | 放回 | 不动 | 不动 | 对话区 |
| `:TO-EDITOR` | `M-右`、`M-下`（输入框） | 不动 | 放回 | 不动 | 编辑区 |
| `:TOGGLE-EDITOR` | Esc（输入框；回合在跑、输入收着时也包括对话区和编辑区） | 放回 | 开/收 | 不动 | 开：编辑区；收：留原处 |
| `:TOGGLE-CHAT` | Esc（编辑区） | 开/收 | 保证开 | 不动 | 放回：进聊天（收着给对话区）；收起：编辑区 |
| `:TURN-END` | 回合结束 | 不动 | 不动 | 展开 | 对话区→输入框；其它不动 |

三条不变量：两列不能都不可见；焦点永不落在不可见/0 行窗格上；**卡片只因 `:TYPE`
展开**。`C-x e` 只改布局、不搬焦点；`Esc`（输入框）才是「开编辑区、字交过去」。

发完一条消息后 `CHAT-COMPOSER-COLLAPSE` 把焦点交给对话区末尾；回合结束
`:TURN-END` 再从对话区交回输入框。

### 2.2 frame 焦点与 OS 失焦

`frame-focus-state` = `:active` / `:inactive`；`frame-visibility` =
`:visible` / `:obscured` / `:minimized` / `:hidden`。只有 **focus-active + visible**
frame 的 binding 收键盘；其余保留 binding 但不收键、不闪、不更新 IME。

- 外部事件统一走 `handle-frame-focus`；各 pane 不得自己监听 WM 事件。
- 失焦：按 [focus-model.md](focus-model.md) §5.5 关闭/提交 IME，暂停闪烁；模态不
  自动关闭，输入暂停；超时/异步会话按 §5.7 定赢家。恢复：恢复原 binding（含 pane），
  不跳到别的窗格；IME 锚点重设；不重放整帧。
- 失焦视觉（含窗格间跳焦点：编辑区 / 对话区 / 输入框）：光标保持实心块、变灰（`:caret-inactive`），选区与选择框当前项改用
  `selection-inactive` 灰底；恢复焦点后回到蓝色。只刷新 chrome/浮层，不重排正文。
- 多 frame：同一时刻只有一个 OS-active frame；各 frame binding 栈独立，键盘路由按
  OS 焦点，不按 `*application-frame*` 猜。验收 `check-os-focus` /
  `check-multi-frame-focus`。

## 3. 光标：一个 position

- session 的 view-state caret 是**每个窗格**的真相；buffer backend 的 document point
  是活动窗格的投影。多窗格各自需要独立 caret，所以物理上不把 point 合并掉；公开写
  入口 `SESSION-SET-CARET`，内部 undo/恢复走 `%SESSION-NOTE-CARET`。
- **移动命令唯一写入口 `DOCUMENT-SURFACE-APPLY-CARET`**：调
  `DOCUMENT-SURFACE-SET-CARET` 做规范化/折叠/选区/point 同步，再统一处理 soft-wrap
  侧、goal column、ensure-visible 与重画。`APPLY-CARET` 的 `:REFRESH` 选
  `:INCREMENTAL`（方向键）、`:FULL`（点击/翻页/跳转）或 `:NONE`（调用方重画，如
  拖选）；拖选和对象点击也走 `APPLY-CARET :REFRESH :NONE`。`SESSION-SET-CARET` 是
  session 层入口，只用于 undo/恢复/编辑提交这类非导航路径。
- 移动按 **unit + direction** 走同一个 kernel（`DOCUMENT-SURFACE-MOVE`）：
  `:character` / `:display-line` / `:line-edge` / `:word` / `:paragraph`。unit
  handler 只回答目标 document 位置
  （path+offset），不碰 view state。
- **软换行侧不是扁平文档特例**：`LAYOUT-CARET`（扁平）与 `LAYOUT-PATH-CARET`（块内
  路径）都报 `BOUNDARY-P`、都接受 `:PREFER-NEXT-LINE`；方向键、点击、拖选共用
  `%DOCUMENT-SURFACE-SOFT-WRAP-SIDE-AT-Y`，块内与扁平用同一边界算法（左沿第 0 列，
  行尾列 = 字符数）。
- **表格 ↑/↓ 同一内核**：单元格内先按块自己的行走；到首/末行后落到相邻行同一列
  （列号夹到末列），只有表格首/末行才离开表格。`Tab/Shift-Tab` 是格间移动
  （`:table-cell`）。
- **公式**：方向键由 `INLINE-OBJECT-MOVE` / `-ENTER` 接管；C-a/C-e/Home/End 走
  `INLINE-OBJECT-LINE-EDGE`，对象没吃才走文本 `:LINE-EDGE`。C-k 清当前格、保留槽与
  结构焦点（`C-c C-k` 删格）；C-↑/C-↓ 先退出公式再走文档段落单位
  （`INLINE-OBJECT-KILL` / `INLINE-OBJECT-PARAGRAPH`）。命令查找按
  `EIKONAL.EDITOR.CHAT` → `SURFACE` → `BASE`。
- **投影审计**：位置真相是 `VIEW-STATE-CARET`，buffer 的 `EDIT:POINT` 只是投影；
  `dev/probes/check-caret-point.lisp` 扫 GUI 树里直接写 point 的站点，并在真实
  buffer surface 上跑移动断言 `caret 行 == point 行`（当前 surface 直写为 0；后台
  buffer/line view 回退才写 point，行内标 `CM2-ALLOW` 并写理由）。

## 4. Esc 的优先级

`COM-FOCUS-ESCAPE` 按这个顺序，前一层存在就不落到下一层。**先跑包级 handler**：
`*FOCUS-ESCAPE-HANDLERS*`（`REGISTER-FOCUS-ESCAPE-HANDLER`）在 `:EDITOR` 兜底分支
里先于内置顺序执行，返回非 NIL 就结束。公式焦点下 math 的 handler 会先离开公式，
所以第 8 层会被顶掉。

1. 补全会话 → 取消补全；
2. 帮助占满窗口 → 关帮助；
3. 临时窗口（list-chats）→ 关闭并销毁；
4. 聊天转录区 → 输入框（`CHAT-INPUT-FOCUS` 只聚焦、不展开卡片，收着时拒绝并返回
   NIL）；输入框收着（回合在跑）时这一层没了，那一支改成开/收编辑区
   （`TOGGLE-EDITOR`）；打字入口走 `CHAT-INPUT-START-TYPING`；
5. 聊天输入框 → 目标编辑取消，否则开/收编辑区；
6. line view → 可编辑 surface；
7. 独立 document 窗口 → 关窗；
8. 主编辑区 surface，且回合在跑、输入收着 → 开/收编辑区（不碰聊天列）；
9. 其它主编辑区 surface → 开/收聊天列（放回时光标进聊天：输入框收得了字就给它，
   否则给对话区；收起回编辑区；都不展开输入卡片）；
10. 其余 → 只提示，不 `frame-exit`。

**任何编辑区/聊天表都不再直接绑 `COM-DOCUMENT-SURFACE-QUIT`。**

## 5. 验收与不做

验收要点：Esc 在任意 owner 组合下只有一个确定答案，任何序列都不 `frame-exit`；
任意导航后 caret 行 == point 行，顶部/底部不环绕，`check-caret-point` 严格模式
surface 直写 0；公式里 C-k 清当前格、C-↑/C-↓ 先退出再段落，不允许“文档光标走
了、公式焦点还藏着”；临时窗口关闭后不在栈、不在 buffer 表、不可再显示；3000 条
消息 + 流式时按住方向键不卡、停键不滑行（p95 < 50ms，目标 < 16ms）。不做：不给
单张表补 Esc fallback；不在焦点判定加新布尔分支；不用全量探针替代真实窗口 trace，
迭代期按 [debugging.md](debugging.md) §0 只跑单审计/秒级检查。
