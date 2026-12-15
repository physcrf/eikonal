# 2026-12-15 思考时连按 Esc 与聊天图标/鲸鱼尾巴突然变大

- 状态：fixed（无 ticket；DSH 会话直接修，未走 eikonal ticket 门）
- 用户报告：刚刚 eikonal 思考的时候，连着按 ESC 的行为不太对。另外聊天面板的图标突然
  变大了，鲸鱼尾巴也变大了。
- 种类：ui
- 目标运行态：思考中（回合运行、输入卡片收起）的聊天/编辑区；另含运行中桌面缩放轮询
  与源码重载交替的状态。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 思考中焦点在编辑区时，`FOCUS-ESCAPE` 走 `:editor` 的 `TOGGLE-CHAT`：第一下收掉聊天列，第二下放回并把焦点搬进对话区，第三下才变成开/收编辑区 | 活镜像（旧定义）从 `:editor` 连续调 `focus-escape`：`FORMULA-EDITOR-EXIT` → `TOGGLE-CHAT (chat NIL)` → `TOGGLE-CHAT (chat T, focus :TRANSCRIPT)` → `COM-CHAT-TOGGLE-EDITOR (editor NIL)` → `COM-CHAT-TOGGLE-EDITOR (editor T)` | 成立：连按行为取决于前一下把焦点搬去了哪 | 思考中编辑区也走 `:toggle-editor`，且不碰聊天列 |
| 2 | 图标/鲸鱼突然变大是因为 `+CHAT-ICON-BOX+` 按 `*UI-SCALE*` 取，而桌面缩放轮询会把启动时的 0.7 直接改成桌面的 1.125；之后源码重载按新比例重算成 29，正文却仍由主题钉在 18 | 活镜像查到 `*ui-scale* = 1.125`；重载前 `+chat-icon-box+ = 18`、重载后 `= 29`，同时 `*font-size* = 18`；轮询代码把 `desktop-scale-factor`（1.125）直接当新 `*ui-scale*` | 成立：图标方框与正文脱节，鲸鱼用同一个方框 | 方框改取 `*font-size*`；轮询先记桌面缩放基线，之后只按新旧比值刷新，不把设计比例当桌面值覆盖 |
| 3 | 是不是正文也一起变大了、只是图标更显眼 | 同一镜像查 `*font-size*` / `*chat-text-style*` / transcript medium text style 都是 18；用户气泡字形高度与重载前一致 | 不成立：正文没变，只有按比例重算的图标方框变了 | 结束 |

## 结论

- 根因：
  - 连按 Esc：思考中（输入收着）只有对话区分支把 Esc 解释成开/收编辑区；焦点落进编辑区后仍按「非思考」的 `TOGGLE-CHAT` 走，前两下在收/放聊天列并把焦点搬走，之后才轮到编辑区。
  - 图标/鲸鱼：桌面缩放轮询把设计比例 `*UI-SCALE*`（默认 0.7）与桌面缩放因子（1.125）画等号，启动 10 秒后改写它；下一次源码重载会把按比例算的 `+CHAT-ICON-BOX+` 从 18 重算成 29。正文由主题/外观设置钉在 18，所以只有图标和用同方框的鲸鱼尾巴突然变大。默认 0.7 本来就是为了不读桌面缩放；轮询只应在相对桌面缩放变化时按比值跟随。
- 改法：
  - `code/gui/clim-esa/escape-command.lisp`：新增 `FOCUS-ESCAPE-THINKING-P`（回合运行且输入不可聚焦）；焦点在编辑区、聊天列可见时也走 `CHAT-LAYOUT-INTENT :toggle-editor`。
  - `code/gui/clim-esa/chat/chat-icons.lisp`：`+CHAT-ICON-BOX+` 从 `(round (* 26 *ui-scale*))` 改为 `(max 1 (round *font-size*))`。
  - `code/gui/clim-esa/gui-events.lisp`：`*SCALE-POLL-BASELINE*` 记录首次桌面缩放；只有相对基线变化且连续两次读到同值后，才用 `*ui-scale* ×（新/旧）` 调 `REFRESH-UI-SCALE`。
- 证据：
  - 新增 `dev/probes/check-chat-thinking-esc.lisp`：6 检查 0 失败（思考中从编辑区连按 5 下，全部只开/收编辑区，聊天列始终可见）。
  - 新增 `dev/probes/check-chat-icon-box.lisp`：3 检查 0 失败（UI scale=1.125、正文 18/21 时方框分别为 18/21）。
  - `dev/probes/check-ui-scale-poll.lisp` 改为验证基线/比值语义：10 检查 0 失败。
  - `check-focus-escape-owner` 6/0；`check-chat-composer-collapse` 6/0；`make test-fast` 539/0；`make test` 388/0。
  - commits：5e42caea
- 未做/注意：
  - 没有重启用户正在运行的 eikonal 窗口，也没有在冷启动活窗里用真实按键复验；活镜像里仍是旧定义（`+chat-icon-box+` 29、`*ui-scale*` 1.125），需要重启后才会加载本次修复。重启后应先确认默认启动的 `*ui-scale*` 保持 0.7、方框 18。
  - 图标方框仍是在加载时按 `*font-size*` 取一次；C-+ / C-- 改字号时不会自动重算（与改前一致）。如需图标永远跟字号实时变化，要再把方框改成函数/外观设置，另开任务。
  - `documentation/chat.md`、`documentation/interaction-state.md` 在本 checkout 里是未跟踪的本地文档，已同步本行为但未进本次提交。
