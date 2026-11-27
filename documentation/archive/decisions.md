# 决定记录

> 删除、停止、以及「就这样了」的决定都记在这里（Q2-C4）：日期 / 决定 / 为什么 /
> 在哪取回或怎么复查。删文件的提交在信息里加 `Removed:`（删了什么 / 为什么 /
> 在哪取回），`tools/check-commit-trailers.py` 会统计「删除类提交缺 Removed 说明」
> 的个数（判据 ≤2）。
> 
> 只记决定，不复制能力表；能力事实仍在 [../status.md](../status.md)。

| 日期 | 决定 | 为什么 | 取回 / 复查 |
| :--- | :--- | :--- | :--- |
| 2026-11-10 | 收回 `check-image-animation-render` / `-surface` 两条 APNG 审计（`98d60f68` 删过），接进 `--full` | Q1-B6 盘点的结论是「保留并接门禁」，删除会让「不在门禁」与「保留」两处记录长期矛盾 | `git show 98d60f68^:dev/audits/check-image-animation-*.lisp`；现在 `--full` 直接跑 |
| 2026-11-11 | C1b 收口：`eikonal.api` 停在 332 个导出（109 stable / 82 experimental / 141 internal），不再继续删 | 141 个 internal 全部有真实消费者；再删只能把单包管道拆成 `eikonal.api.internal`（跨 9 仓改造），收益只是「防止误用」，而「两个包共用一个 internal」审计已经拦住真正的风险。承诺面 109 + 82 = 191，已低于原目标 200 | 出现第三方插件或第二个使用者时，按 [engineering-roadmap.md §5 C1b](2026-11-engineering-roadmap.md) 拆 `eikonal.api.internal`；`api-stability.md` 的规则不变 |

| 2026-11-11 | G1 `document-position` 参数类型暂缓 | 「行列 → 路径」的映射只对 text 文档成立，tree 文档没有统一行列；现在也没有命令在用它 | 出现需要它的命令时，先定映射口径（text 才有行列；tree 用 path+offset），再按 G1 的 6 类一起收 |
| 2026-11-11 | G2a `document-table-cell` 参数类型暂缓 | markdown 表格是 codec 的 `:table` 块（header/rows 在属性里），树文档里没有可寻址的单元格节点 | 树模型给单元格路径，或 G2b 的 presentation 先给出 cell handle |
| 2026-11-11 | G2b `accept`（presentation 当命令参数交回）暂缓 | 迷你缓冲上的 CLIM `ACCEPT` 路径不可用（`read-minibuffer-line` 文件头记了两种失败模式），G1 的 accept 路线还没落地 | G1 把 `read-command-arguments` 接到 accept 之后，用 `document-block-path` 的 translator 做第一个用例 |
| 2026-11-26 | G2a/G2b `document-table-cell` 解冻 | CP2/UD2 之后表格单元格是真正的 `:table-cell` 块节点（路径 `0.0.0`），presentation 与 `parse-command-argument` 都能按路径解析；不再受「没有可寻址 cell path」限制 | 已用 `check-block-arguments` 24 项验证；`document-position` 仍暂缓 |
| 2026-11-11 | G3（自建 displayer / CLIM 增量重画）暂停 | G3s 记录说明：版面已便宜（缓存命中 0ms），贵的是画（20k 行视口 61ms）；切片要真实窗口量每步耗时，当前环境跑不了 frame 夹具 | 能在真实窗口里量「整屏 vs 块级增量」每步耗时，并按 G3s 的 30% 门槛决定；G3s 记录已列好要改的 5 个调用点 |
