# 2026-12-25 行尾空格不算宽度：标题末尾敲空格光标不动、退格不删空格

- 状态：patching（L1 离屏探针已红→绿；L3 活窗口待重启加载后验证）
- 用户报告：「空格也算是内容的一部分」——标题 `Non-additivity over baths (` 末尾敲空格后光标一格都不动（空格不可见），按退格也不删这个空格。
- 种类：layer
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 行尾空白被 `%TRIM-TRAILING-WHITESPACE` 裁掉后丢失 | 探针：`line-box-trailing` 有宽 14.0 的盒 | 排除 | 看取几何的路径 |
| 2 | `%LINE-TRAILING-STOP-X` 找不到行尾盒 | 光标位置是块尾缝隙 `#(i 1)@0`，行尾空格盒右缘是 `(i 0)@len`（同一个缝隙的两种拼法）；`TEXT-BOX-COVERS-POSITION-P` 只按拼法比较，`%GAP<=` 判 `(i 1)@0 <= (i 0)@len` 为假 → 返回 NIL，回退到裁剪后的行宽 56 | 根因 | 认同一个缝隙，命中盒右缘时按盒右缘取偏移 |
| 3 | 行宽本身不含空格 | 行宽 98 = 内容盒 28+70，空格盒 14 单独在 trailing 里 | 排除 | — |
## 修法

`code/typesetting/content-lines.lisp`：`%GAP<=`、`TEXT-BOX-COVERS-POSITION-P`、`%LINE-TRAILING-STOP-X` 接受 `DOCUMENT`，用 `POSITION-SAME-GAP-P` 认同一个缝隙；命中盒右缘时偏移取盒右缘（否则是 0 → 落回空格之前）。`LAYOUT-STOP-GEOMETRY` 把 `(layout-document layout)` 传下去；行尾盒与内容盒共用新的 `TEXT-BOX-STOP-OFFSET`（第一版只在行尾盒里取盒右缘偏移，内容盒命中同一缝隙时仍按 `DOCUMENT-POSITION-OFFSET = 0` 取，光标退回盒左缘 —— typesetting 套件 `STOP-GEOMETRY-WALKS-TRAILING-WHITESPACE` 变红 0.0 vs 16.0，改成共用一个取偏移的函数后转绿）。

## 验收

- 探针：`dev/probes/check-trailing-space-width.lisp`（6 检查 0 失败）
- 父提交 5077e6c8（红：caret-x=56.0 = before-space-x，删除后 56.0 → 56.0）
- HEAD c9636ba0（绿：caret-x=70.0 = 56.0 + 14.0；删除后 70.0 → 56.0）
- `repair-verify`：VERIFY PASS（HEAD 绿 / HEAD^ 红 / `check-backspace-trailing-space.lisp` 仍绿）
- `make test-fast`：507 / 6446 / 539 检查，0 失败（含 typesetting 的光标几何套件）
- L3 活窗口：待重启加载后在 derivations.eikon 标题末尾敲空格再退格，截图 `/tmp/eikonal/trailing-space-live.png`
- commits：c9636ba0（fix + probe）
