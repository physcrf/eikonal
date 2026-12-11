# UP1 表格单元格里的上/下循环（transcript）

状态：design（2026-12-11）；拥有文件：`code/gui/clim-esa/document-surface-motion-core.lisp`、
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
