# 决定记录

> 删除、停止、以及「就这样了」的决定都记在这里（Q2-C4）：日期 / 决定 / 为什么 /
> 在哪取回或怎么复查。删文件的提交在信息里加 `Removed:`（删了什么 / 为什么 /
> 在哪取回），`tools/check-commit-trailers.py` 会统计「删除类提交缺 Removed 说明」
> 的个数（判据 ≤2）。
>
> 只记决定，不复制能力表；能力事实仍在 [../status.md](../status.md)。

| 日期 | 决定 | 为什么 | 取回 / 复查 |
| --- | --- | --- | --- |
| 2026-11-10 | 收回 `check-image-animation-render` / `-surface` 两条 APNG 审计（`98d60f68` 删过），接进 `--full` | Q1-B6 盘点的结论是「保留并接门禁」，删除会让「不在门禁」与「保留」两处记录长期矛盾 | `git show 98d60f68^:dev/audits/check-image-animation-*.lisp`；现在 `--full` 直接跑 |
| 2026-11-11 | C1b 收口：`eikonal.api` 停在 332 个导出（109 stable / 82 experimental / 141 internal），不再继续删 | 141 个 internal 全部有真实消费者；再删只能把单包管道拆成 `eikonal.api.internal`（跨 9 仓改造），收益只是「防止误用」，而「两个包共用一个 internal」审计已经拦住真正的风险。承诺面 109 + 82 = 191，已低于原目标 200 | 出现第三方插件或第二个使用者时，按 [engineering-roadmap.md §5 C1b](../engineering-roadmap.md) 拆 `eikonal.api.internal`；`api-stability.md` 的规则不变 |
