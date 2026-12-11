# UP1 表格单元格里的上/下循环（transcript）

状态：completed（2026-12-11，结果见 §6）；拥有文件：`code/gui/clim-esa/document-surface-motion-core.lisp`、
`dev/probes/check-table-cell-up-down.lisp`。**先红后改，不要动重画路径。**

## 1. 症状与现场

用户报：光标走到截图表格「截图」两个字处，按上/下进入循环（A→B→A），屏幕上的
光标块来回跳。活窗口 80 个位置逐个试（`%document-surface-move-display-row`，`side :next`）：

```text
:STUCK-DOWN 17 / 80     ; 向下同一索引
:STUCK-UP    0
:A-1217-DOWN (1217 1)   ; 1217:0 向下 → 1217:1：索引不变，只挪一个 offset
:A-1217-UP   (1210 14)
```

索引 1217 是一个表格单元格：**同一索引里有多个 offset 落点**，所以按「位置和亲和
都没变」判卡住会放它过去；用户看到的是 `1217:0 → 1217:1 → …` 的小步原地转。

## 2. 先做复现（红）

同一份脚本、同一批 80 个索引，分别在**旧代码**和候选修改上跑，得到两张表；旧代码
`STUCK-DOWN > 0` 才算复现。落点判重按**版面几何**（内容行 y + 列 x），不要按文档
位置/索引/亲和——`1217:0` 与 `1217:1` 的文档位置不同、屏幕格相同。

建议直接做成 `dev/probes/check-table-cell-up-down.lisp`（离屏 frame + 真实会话/合成表格）：

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --load dev/probes/check-table-cell-up-down.lisp
```

## 3. 验收（绿）

- 探针：80 个位置里 `STUCK-DOWN` / `STUCK-UP` 都为 0（或每个「卡住」都有明确的
  表格行/列理由，并在探针里列出来）。
- 活窗口：`editor-act {op:"input", keys:"down down ...", pane:"transcript", steps:true}`
  每步的 caret `screen` 矩形必须变；连续两步相同就是红，`SAME-SCREEN` 会直接标出来。
- 软换行边界两侧的可见切换（位置同、亲和变）不算卡住，但屏幕矩形必须变。

## 4. 约束

- 只改 `document-surface-motion-core.lisp`；**冻结** `document-surface-paint.lisp` /
  `document-surface-repaint.lisp` / 滚动/跟底路径（另两个症状已有提交，别混进来）。
- 判据用屏幕几何（line y + x），不要用位置/亲和；`steps:true` 是最终仲裁。
- 一个 commit = 一个修法 + 一个探针；探针必须先红。
- 当前基线：`6714f9f0` 的「不同位置才停」循环在；`7e54b541` 的 visited-set 修改已被
  `497a0c13` 回退（它让光标完全不能动）；HEAD 含 `16ca5c3f`（`steps` 工具）。
- 开工前 `./dev/agent-lock.sh acquire "UP1"`，结束提交/回退后 release。

## 5. 新会话 brief

只带这一页 + `editor {op:"state"}` / `editor-act {op:"input", steps:true}` 的用法；
不要继续在 4k 条消息的旧会话里重推。先跑第 2 节拿到红表，再动代码。

## 6. 结果（2026-12-11，completed）

改了什么（只动拥有的两个文件）：

- `code/gui/clim-esa/document-surface-motion-core.lisp`：
  1. `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 的候选行必须与当前行 `CONTENT-LINE-Y` 不同、
     且方向一致（↓ 要更大、↑ 要更小）。原来「文档顺序的下一行」在表格里可能是同一行的
     另一格，单元格折行时甚至是文档顺序排在上一行之后的行 —— 按 ↓ 落点却回到同一格/往上。
  2. 判重从「位置+亲和没变」换成**屏幕几何**：新增 `+DISPLAY-ROW-CELL-TOLERANCE+` 与
     `%DOCUMENT-SURFACE-SAME-DISPLAY-CELL-P`（`LAYOUT-STOP-GEOMETRY` 的 x/y 都在容差内
     就是同一格）。旧的「位置/亲和都没变」判断留着当快速路径，两种情况都继续同方向走一行。
  3. 没有动 `document-surface-paint.lisp` / `document-surface-repaint.lisp` / 滚动/跟底。
- `dev/probes/check-table-cell-up-down.lisp`（新增，不进 `make test`）：离屏 frame + 合成
  表格（表格前文字 + 2×2 单元格 + 折行长单元格 + 表格后文字）；逐位置扫 ↓/↑ 并用屏幕格
  判 `同一屏幕格` / `反向` / `不换行`；再从「截图」那一格（几何选取：表格第一行最右的
  停靠位置）走 `DOCUMENT-SURFACE-MOVE-CARET` 连按 5 次 ↓/↑，同样的判据。

跑过的命令与数字：

- 红前（`git checkout` 掉 motion-core 的修法，探针不变）：
  `SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-table-cell-up-down.lisp`
  → exit 1，14 项 2 失败：`表格里 ↓ 方向朝下 wrong-way-down=3`、
  `「截图」格里连按 ↓ 5 次每步朝下 wrong-way-down=2`（53 个位置里 ↓ 落到上一行 3 次）。
- 绿后（同上命令，带修法）→ exit 0，14 项 0 失败；扫描：同一屏幕格 ↓0 ↑0、反向 ↓0 ↑0、
  不换行 ↓0 ↑0、正常 ↓47 ↑46、走不动 ↓6 ↑7（头/尾，正常）。
- `make test` → `@@@ 核心检查合计 = 383，失败 = 0`、`@@@ TEST-OK`。
- `dev/probes/check-chat-transcript-up-motion.lisp` → 5 项 0 失败（上一条「块内多行」修复
  没回归）。

遗留：

- 探针的合成表格**没能造出「同一屏幕格」**：`STUCK-DOWN/UP` 在旧代码上也是 0，红的是
  「反向」与连按里的反向步。现场那张表在对话记录里，`1217:0` 与 `1217:1` 同一格来自那份
  真实文档的单元格几何，这里没有那份文档（工作区里的 `mnd.eikon` 没有表格）。要覆盖「同一
  格」需要一个 x 重复的单元格（行尾空白/零宽缝隙）或那份文档。
- 表格里按 ↓ 仍可能落到下一行的**左边一列**（`LAYOUT-GAP-AT-PIXEL` 只认 y，取该 y 的第一
  行）。属于「保持列号」，不在本任务范围内；本任务只改 motion-core。
- `dev/probes/check-cursor-motion.lisp` 在 HEAD 上就 `read` 失败
  （`EIKONAL.TYPESETTING:LAYOUT-PATH-CARET` 在 CM3 之后已不存在），所以没拿它做回归对照。
- 活窗口 `editor-act {op:"input", keys:"down ...", pane:"transcript", steps:true}` 这一步
  没在本会话里跑（会话的对话区没有那种表格）；`steps:true` 仍是最终仲裁。
