# 2026-12-25 数学环境里键入 d 后按 Tab 应能给出正体 d（uprt "d"）

- 状态：closed（ticket `20261225-122502-1373`）
- 用户报告：数学环境里面d接tab里面应该有正体d（用户原话）。实际 Tab 变体环为 d → delta → mathd → partial，其中 mathd 落在斜体 d 上，与已键入的 d 字形相同，永远走不到正体 d。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | d 的变体环里没有直立条目（`+formula-variant-cycles+` 的 d 行为 `("d" "delta" "mathd" "partial")`） | 实时镜像查 `formula-editor-complete-variant` 循环，逐项打印变体名与表达式 | 命中：环里 `mathd` 映射到码位 100（斜体 d），与已键入的 d 字形相同，故 Tab 看似原地不动 | 在环中加入 `(:upright "d")` 条目并让变体键识别直立原子 |
| 2 | Tab 落点不是 `math-upright` 节点而是内部表达式 `(UPRIGHT "d")` | 装好直立原子后查 `formula-expression` / `node->form` | 排除（认知修正）：表达式层是 cons `(UPRIGHT "d")`，页面形式由 `node->form` 得 `(uprt "d")`；变体键需同时识别节点与内部 cons 形式 | 两处都识别：节点走 `formula-tree-p`，cons 认 `UPRIGHT` 头 |
| 3 | 光标已在正体 d 上时 Tab 无变体 | 探针第 6 项：先装 `(uprt "d")` 再新建编辑状态聚焦并按 Tab | 命中：键取到 NIL，候选为空 | 同假设 2 的 cons 分支修复后得到 `delta` |
## 验收

- probe：check-math-upright-d-tab.lisp（6 项检查）
- 父提交：`f4904c8c`（HEAD^）：FAIL 4/6（Tab 第 3 次仍为 partial，取不到 `(uprt "d")`；已有正体 d 上 Tab 返回 NIL）
- 证据：HEAD `ef874569` 探针 `MATH-UPRIGHT-D-TAB-OK checks=6 failures=0`；`make test-fast` 539/539 通过
- 说明：本次为纯公式层（code/math/structure.lisp）修复，验收为 L1 离屏探针；实时窗口里键入 d→Tab 的冷启动确认待下次重启镜像后补
- commits：ef874569
