# 剩余工作（目标 1、3、4）

> 最后更新：2026-10-27
> 目标：`做1,3,4`
> 状态事实源仍是 [status.md](status.md)；本文件只列**剩余工作、验收标准和推进顺序**。

## 0. 一句话

- 第 3 项（Markdown 表格单元格）已完成，只剩边界打磨。
- 第 4 项（每窗独立 undo）已完成“每窗独立栈 + 栈顶保护”，严格的任意乱序撤销仍未做。
- 第 1 项（主聊天面板进 surface、删除过渡层）进行中：surface 桥、默认切换和基础命令已接，
  **聊天专属命令迁移和旧窗格删除**尚未完成。

## 1. 已完成基线

| 项 | 内容 | 提交 |
| --- | --- | --- |
| 3 | Markdown 表格识别 + 单元格编辑（`C-c C-e`、上/下一个单元格） | `6420bcd` |
| 4 | per-session undo/redo 栈 + 全局栈顶保护 | `9732f62` |
| 1 | 主聊天面板 surface 桥、切换与刷新 | `1fd586a` |
| 1 | surface 激活时走 document 命令表 | `ad3c374` |
| 1 | surface 按节点上下移动 | `84794b0` |
| 1 | `chat-surface-table`：Tab 折叠、`C-c C-f` 跟底 | `c374aa9` |

当前门禁基线：`make check` 通过，`make audit` 79 个全过，`make workspace` 通过。
（自动切 surface 的改动尚未提交，见 §5。）

## 2. 第 1 项：主聊天面板进 surface

### 2.1 当前进度

已经具备：

- `chat-transcript-surface-pane`：主聊天区里的只读 document surface；
- `make-chat-transcript-surface-session`：聊天会话 → 只读 session；
- `toggle-chat-transcript-surface`：旧自绘窗格 ↔ surface；
- `*chat-transcript-surface-default-p*`：有会话后自动切 surface（**未提交**）；
- `chat-surface-table`：继承只读 surface 的查看/移动/复制；
- Tab 折叠当前消息、`C-c C-f` 跟底；
- 方向键、翻页、`M-w`、`Esc` 等基础 surface 键；
- 刷新钩子在 surface 激活时重建 session。

仍未具备：

- surface 成为**唯一**聊天转录视图；
- 聊天专属命令全部迁到 surface；
- 旧 `chat-transcript-buffer-pane` 及其缓存/命令删除。

### 2.2 剩余任务

#### A. 自动切 surface 收尾（P0，约 0.5 轮）

- [ ] 重跑 `check-chat`、`check-chat-stream`、`check-chat-transcript-pane`、
      `check-chat-document`。
- [ ] 补一个真实 frame 的自动切换审计：有会话后 `frame-chat-transcript-surface-active-p`
      为真，surface session 有内容。
- [ ] 跑完整 `make check` / `make audit` / `make workspace`。
- [ ] 提交“自动切 surface”改动（只提交本目标 hunk，不带上无关的 composer 修改）。
- [ ] 确认 `*chat-transcript-surface-default-p*` 的行为：新会话自动切；用户手动切回后
      不被下一次刷新强行切走。

#### B. 聊天命令迁移（P0，约 2–3 轮）

按优先级：

- [ ] **消息级选区/复制**
  - 点击/拖动按消息或字符建立选区；
  - `M-w` 复制 surface 选区；
  - 保持现有聊天复制的纯文本/Markdown 语义。
- [ ] **折叠**
  - surface 光标落在折叠摘要行时也能 Tab 展开/收起；
  - `C-x t` 全部展开/全部收起仍作用于当前会话；
  - 折叠后光标位置和跟底行为正确。
- [ ] **搜索**
  - `C-s` / `C-r` 在聊天 surface 上搜索消息正文；
  - 命中滚动/选区与现有聊天搜索一致；
  - 没有命中时给出消息。
- [ ] **焦点与返回**
  - surface → 输入框的返回键（现有聊天面板的等价操作）；
  - 输入框 → surface 的焦点切换；
  - 状态行按钮/发送/打断不因 surface 改动失效。
- [ ] **点击与链接**
  - surface 里点击消息、链接、图片、工具卡不误触；
  - 需要对象/链接动作时接到现有聊天命令。
- [ ] **实时与跟底**
  - 流式回答/思考仍自动更新；
  - 用户上滚后不强行拉回底部；
  - 新消息追加时跟底状态正确。
- [ ] **聊天状态行**
  - 发送中/可打断/错误等状态与 surface 视图同步。

#### C. 删除旧过渡层（P0，约 2–3 轮）

- [ ] 清点 `chat-transcript-buffer-pane` 的调用点：
  - `frame-chat-buffer-pane` / `frame-chat-buffer-scroller` / `frame-chat-buffer-buffer`；
  - `chat-transcript-view.lisp`、`chat-transcript-caret.lisp` 中的旧绘制/光标代码；
  - `chat-transcript-table` 与旧滚动/折叠/复制命令。
- [ ] 将仍被 surface 复用的纯逻辑（会话 document 投影、折叠状态、消息查找）抽成公共函数。
- [ ] 删除旧窗格、旧 scroller、旧命令表和仅旧路径使用的缓存槽。
- [ ] 删除或改写 `toggle-chat-transcript-surface` 的“切回旧窗格”分支。
- [ ] 更新 `frame:windows` 过滤、聊天生命周期清理和命令表选择。
- [ ] 更新审计：
  - `check-chat-transcript-pane` 改为 surface 版本或退役；
  - `check-chat-document` 覆盖 surface 命令；
  - 全量 79 个审计仍通过。

#### D. 回归与收尾（P0，约 1 轮）

- [ ] 真实窗口/离屏截图检查：消息、代码卡、表格、公式、图片、折叠、选区、滚动条。
- [ ] 长会话首帧与追加性能不退化（记录数字）。
- [ ] `status.md`、`CHANGELOG.md`、`dev/audits/README.md` 更新。
- [ ] 删除旧代码后跑 `make check` / `make audit` / `make workspace`。

### 2.3 验收标准

- [ ] 新开聊天、已有聊天都默认显示 document surface；
- [ ] 输入框仍是独立文本 surface，打字/发送/历史/补全不受影响；
- [ ] 聊天转录的折叠、选区、复制、搜索、跟底、状态行都有 surface 版本；
- [ ] `chat-transcript-buffer-pane` 不再出现在主聊天面板；
- [ ] 旧过渡层代码删除，仓库里没有“切回旧窗格”的运行时分支；
- [ ] 79 个审计全过，`make workspace` 通过。

## 3. 第 3 项：Markdown 表格单元格

已完成主路径。剩余是边界和体验：

- [ ] 单元格内容里的 `\|` 转义；
- [ ] 分隔行（`| --- |`）不允许编辑，或给出明确提示；
- [ ] 空单元格、只有空白的单元格；
- [ ] 单元格内 `|` 的写入策略（拒绝或自动转义）；
- [ ] 上/下单元格跨行移动（当前只在当前行内循环）；
- [ ] 列宽/对齐不因替换内容被意外重排；
- [ ] 命令取消（minibuffer 空输入）不产生空撤销条目；
- [ ] `check-markdown-structure` 补上述边界，保持 37+ 项。

预计：**0.5–1 轮**。

## 4. 第 4 项：每窗独立 undo

### 4.1 已完成语义

- 每个 `document-session` 有自己的 undo/redo 栈；
- `session-edit` 把命令事务记进本 session；
- `session-undo` / `session-redo` 只操作本 session 的栈；
- 只有本 session 最新事务仍是 document 全局栈顶时才撤销；
- 别的窗格之后编辑过时，本窗格撤销返回 NIL，不会误撤别人的编辑。

`check-document-surface` 已有 52 项覆盖共享 document、两窗独立撤销/重做。

### 4.2 若接受当前语义

- [ ] 在文档里明确写“每窗独立栈 + 栈顶保护”，不宣称任意乱序独立；
- [ ] 补一条真实分窗撤销的离屏回归；
- [ ] 收尾即可。

预计：**0.5–1 轮**。

### 4.3 若要求严格任意乱序撤销

需要真正的独立历史或操作变换（OT/rebase）：

- [ ] 为每个窗格记录可重放的命令级变更；
- [ ] 处理“A 窗格撤销旧编辑、B 窗格之后又编辑”的位置变换；
- [ ] 冲突时的合并/拒绝策略；
- [ ] 大量并发/交叉编辑审计；
- [ ] 性能与内存上限。

预计：**3–5 轮**，风险高，不建议作为第 1、3 项之前的工作。

## 5. 当前工作树与风险

提交前必须确认：

- `code/gui/clim-esa/chat/chat.lisp` 有一段**不是本目标改的** composer 圆角修改；
  提交时只暂存本目标的 hunk，不要整文件 `git add`。
- 自动切 surface 的改动尚未提交，`make audit` 被中断过一次，需要重跑。
- 工作树还有未跟踪/并行的 documentation 修改（如 `documentation/image.md`），
  不要误纳入本目标提交。
- 第 1 项删除旧窗格时，先清点 `chat-transcript-view` / `chat-transcript-caret` 的复用，
  避免把聊天搜索/折叠仍需要的纯逻辑一起删掉。

## 6. 建议推进顺序

1. 自动切 surface：重跑审计、补 frame 测试、提交。
2. 消息级选区/复制、折叠摘要、搜索、焦点与状态行。
3. surface 设为唯一视图，删除旧窗格与旧命令表。
4. 表格边界打磨（可在第 1 项中间穿插）。
5. 第 4 项按“栈顶保护”语义收尾；如要 strict，再单独立项。
6. 全量回归、文档、截图。

总预计：

- 接受当前 undo 语义：**5–8 轮**；
- 严格独立乱序 undo：**8–13 轮**。

## 7. 验证命令

```sh
cd eikonal
make check
make audit
make workspace
```

针对性审计：

```sh
cd eikonal/dev/audits
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-document.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-surface.lisp
sbcl --non-interactive --load check-markdown-structure.lisp
```
