# 2026-12-25 公式里光标在直立文字叶内部按退格报「删除没被接受：(EMPTY) 不是 VECTOR」

- 状态：closed（ticket `20261225-162817-9389`）
- 用户报告：光标所在位置按BS显示删除不被接受（derivations.eikon 列表项 2 的公式里，光标在 upright 文字 d 内部，按 Backspace 状态栏显示「删除没被接受：The value (EMPTY) is not of type VECTOR when binding #:V0」，文档不改）
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 |  |  |  |  |
## 验收

- probe：（未登记）
- 父提交：（未登记）
- 证据：（未登记）
- commits：80e5952a

## 备注

根因：点进直立文字叶 `(upright "d")` 后光标路径是叶内部 `(0 0)`、偏移 1（d 之后）。`FORMULA-EDITOR-BACKSPACE-BODY` 第 2 步把最后一个字符删空时，用当前路径 `(0 0)` 造空槽并 `FORMULA-EDITOR-REPLACE-CONTENT`，把 `(EMPTY)` 写进 upright 节点的参数，节点构造器报 `The value (EMPTY) is not of type VECTOR when binding #:V0`（`api:inline-object-delete` 捕获后显示「删除没被接受」）。修复：删空时把空槽装在叶所属的格子路径（`butlast path`，即 `(0)`），先在同一次撤销 run 内把光标移到该格再替换。探针 `dev/probes/check-math-bs-undo.lisp` 新增 1b 节（叶内部路径 (0 0) 偏移 1 退格 → `(LIST (EMPTY) TAU = D T)`，焦点落回 `(0)`）：父提交红（`:LEAF-ERROR`），HEAD 绿（10/10）。活窗口真实退格键：editor rev 27→28，公式首格清空，状态栏无错误（截图 /tmp/eikonal/bs-leaf-fixed.png）。
