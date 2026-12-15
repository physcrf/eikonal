# 2026-12-15 思考时聊天输入卡片时隐时现

- 状态：fixed（无 ticket；DSH 会话直接修，未走 eikonal ticket 门）
- 用户报告：eikonal 聊天面板思考的时候，输入框时隐时现。按道理应该是折叠起来的。
- 种类：ui
- 目标运行态：离屏 editor frame；真实聊天列的 rack 分配与 live 窗格显隐

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 收起标志被焦点 / 定时器 / 任务条重新展开 | 读 `chat-layout-state.lisp`、`chat-input-history.lisp`、`chat-status-render.lisp`；探针里 `frame-chat-composer-expanded-p` 始终是 NIL | 不成立：状态没翻，是矩形没缩 | 查 rack 布局 |
| 2 | `chat-rack-pane` 把 `sheet-children` 当挂载顺序，导致剩余高度分给输入卡片 | 探针打印顶层子窗格顺序 `(composer status live scroller)`；CLIM 的 `adopt-child` 是前插，`sheet-children` 后进先出；`allocate-space` 却按挂载顺序取 `(rest children)` | 成立：卡片收起后 `card-height=0` 但 region 仍高 97；live 显示时 0，隐藏又回 97 | 反转 children 后重排 |
| 3 | 卡片收起后转录区接走高度，但没有重画 | `check-send-bubble-text` 在只修假设 2 时红（气泡墨迹 701→621）；补重画后绿（701→701） | 成立：高度变化后需要刷新 surface | 只在转录区高度真的变化时刷新，跟底时同步滚到新底部 |

## 结论

- 根因：`chat-rack-pane` 的 `allocate-space` 用错了 `sheet-children` 的顺序，本来给转录区的剩余高度落到了输入卡片上；实时思考窗格显隐时这块高度被挤走又回来，卡片就时隐时现。修好后转录区会真正变高，而旧代码没有重画新露出的区域，所以还要补一次重画。
- 改法：
  - `chat-composer.lisp`：先反转 `sheet-children` 恢复挂载顺序，再按同序分高。
  - `chat-composer-state.lisp`：转录区高度变化时，跟底则滚到新底部，再刷新 transcript surface；高度没变不刷。
- 证据：
  - 新增探针 `dev/probes/check-chat-composer-collapse.lisp`：6 检查 0 失败（收起后 region=0、ring=NIL，live 反复显隐时保持 0，能再展开）。
  - `check-send-bubble-text` 6/0；`check-composer-corners` 16/0；`check-chat-live` 5/0；`check-chat-caret-repaint` 14/0；`check-chat-caret-stream-sync` 6/0；`check-chat-status-font-size` 5/0；`check-composer-decoration-recursion` 3/0。
  - `make test` 388 检查 0 失败；`make test-fast` 539 检查 0 失败（6185 项 pass，0 fail）。
  - commits：1b525df5

### 排除/注意

- `check-chat-transcript-real-up` 当时在最新真实会话上仍报 1 处连按上键死步（322 步）；换成 12-12 的会话文件 4/4 通过。本次只动 rack 布局与转录区重绘，未改光标移动逻辑，该探针又依赖用户正在增长的会话文件，需单独复核。
