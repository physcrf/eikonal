# 详情宿主与协议（上列表、下详情）

> 状态：current；最后核对：2026-12-21。相关：[dired.md](dired.md)、[chat.md](chat.md)、
> [gui-packages.md](gui-packages.md)。实现见
> [detail-pane.lisp](../code/gui/clim-esa/detail-pane.lisp)、
> [dired-info.lisp](../code/gui/clim-esa/dired-info.lisp)、
> [chat-list-detail.lisp](../code/gui/clim-esa/chat/chat-list-detail.lisp)。

## 0. 一句话

「上面是列表、下面显示详情」共用的是**详情宿主、选择/详情协议和卡片视觉**，不是列表。
dired 的 document surface、`*Chats*` 缓冲区、聊天转录投影保持各自实现；详情宿主只负责
挂在编辑列底部的卡片、内边距、高度策略、挂载/摘掉和刷新生命周期。

## 1. 数据源协议

`detail-source` 是 eikonal.editor.base 里的一个小结构（不是 CLOS 层）：

| 槽 | 约定 |
| :--- | :--- |
| `selected` | `(funcall selected frame)` 返回 `(values item key)`；没有选中给 NIL。`key` 必须稳定（dired 用条目路径，聊天用会话 `:id`；没有 id 退回对象本身）。 |
| `render` | `(funcall render pane item inner-x inner-y inner-width inner-height)` 只画内区；卡片壳、圆角和内边距由宿主画。 |
| `mode` | `:selection`（选中变化时重画）或 `:live`（源自己沿用节流/直画，宿主不新起定时线程）。 |
| `height-policy` | 以编辑区总高为参数的高度策略函数；缺省 `default-detail-height`。 |
| `empty-text` | 源没有 `render` 时的空态文字；普通 source 自己处理空态。 |

选择 key 是**身份**，不是显示下标：dired 用条目路径，聊天用会话 id（`chats-fold-key`）。
同 key 下内容变化（重命名、归档、运行状态、消息数）由列表侧显式刷，或连同自己的状态签名
决定是否 `:force t`；宿主仍只在一处记「上次画出的 key」。

## 2. 宿主与生命周期

`eikonal.editor.base`：

- `detail-pane-ensure frame source &key container`：挂在编辑列底部（缺省
  `frame-editor-column`），幂等；换源保留同一张 pane。返回 pane。
- `detail-pane-detach frame`：摘掉 pane 和 source，幂等。
- `detail-pane-refresh frame &key force`：选择模式比较 key，key 未变不重画；`:force` 为真
  或挂载后第一次刷新时重画。`:live` 源不依赖宿主定时器。
- `detail-pane-attached-p frame`、`detail-pane-height-for frame column-height`。
- 宿主本身是 `detail-pane` 窗格，frame 槽是 `frame-detail-pane` / `frame-detail-source`；
  焦点仍是列表，详情窗格不接键、不进焦点管理器。

高度策略集中在 `default-detail-height`：沿用 dired 的 0.40 比例与 180–300@26px 上下限（缩放
后取整），只有一个地方计算；无源或无 pane 时高度为 0。尺寸预摆、空间要求和放置只在
`windows-layout` 问 `frame-detail-pane` 与 `detail-pane-height-for`，不再有 dired 特判。

卡片壳在 `display-detail-pane` 里画：`card-margin`、`choice-card` / `choice-card-border`、
圆角 token 与内边距和旧 dired 摘要一致；source 只画内容区。

## 3. 当前两个客户

### dired

`dired-info.lisp` 只保留 `dired-detail-source` 和 `dired-detail-render`：目录统计、选中条目
的权限/大小/时间/类型、目录内容预览（按目录 mtime 缓存）仍由它画。`dired.lisp` 打开临时页
后调用 `detail-pane-ensure`，刷新路径调用 `detail-pane-refresh`；`temporary-window.lisp`
的关闭路径调用通用 `detail-pane-detach`。dired 高度保持 0.40，不再有 `dired-info-pane`、
dired 专用 ensure/teardown/relayout 或高度常量。

### `*Chats*`

`chat-list-detail.lisp` 的 source 取 `chats-current-session`，key 用会话 id（没有 id 退回
对象）；内区画标题、工作区、归档/运行状态、消息条数、最后活动时间、创建时间和最近消息
预览（复用 `chats-message-preview-lines`），不复制完整消息流。默认 `TAB` 行内展开与底部
概览并存，删 TAB 不在这个协议的决定里。

`chats-show` 在清单装好后挂 source；清单光标移动的 caret hook、`chats-render` 之后、
以及 `refresh-chat-status`（运行状态变化）都会 `detail-pane-refresh`/tick。关闭临时窗口时
由通用 `detail-pane-detach` 摘掉。

## 4. 不变量

- 选择 key 稳定；无选中/表头/空清单给空态，不往错误收件箱冒红字。
- `ensure`/`detach` 幂等；关闭临时页先恢复旧 session/布局再摘详情，不留悬挂 pane/source。
- 详情是列表的被动附属，不抢焦点，不改列表键位、折叠、排序或搜索。
- 视觉只用主题 face/token；卡片壳只有一份；不写死新颜色。
- 详情刷新不触发转录重投影、整页重排或 document-surface 热路径重建。

## 5. 验证

- `dev/probes/check-detail-pane.lisp`：挂载/换源/摘掉幂等、无源高度 0、策略高度、key 不变
  不重画、key 变化重画、dired 临时页挂上/关闭/重开、空目录。
- `dev/probes/check-chats-detail.lisp`：清单选中变化、表头空态、重命名/归档/运行状态刷新、
  关闭和重开。
- dired 迁移的同尺寸离屏像素对照：选中文件、选中目录、空目录和 640×700 窄窗与迁移前
  基线的 diff 均为 0。真实 X11 窗口另抓截图；HiDPI 2× 离屏也逐像素一致。
