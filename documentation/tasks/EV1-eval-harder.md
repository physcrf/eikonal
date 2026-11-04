# EV1 — Tier B 评测集加难（P2 判据的最后一格）

> 状态：**进行中**；2026-11-04 建立。owner：本轮会话。
> 上位：[platform-roadmap.md](../platform-roadmap.md) P2 判据、[status.md](../status.md) §4。
> 相关：[eikonal.harness/docs/action-space-modes-plan.md](../../../eikonal.harness/docs/action-space-modes-plan.md)
> §10.4b（Tier B 45/45 已打满，对当前模型没有区分度）。

## 0. 为什么要做

P2 的判据是「评测集上 pass/回合数有可测改善」。机制（E2/E3/E4a/AM1/ED1）都齐了，
但 core 集 15 任务 × 3 次在 deepseek-flash 上 **45/45 全过**——天花板效应，配对检验
没有信号，所以「可测改善」这一条**没法判决**。不补评测，P2 就只能一直挂着。

## 1. 本轮已落地（2026-11-04）

`dev/eval/tier-b.lisp`：

- 任务加了 `:set` 归属：`core`（原 15 个，默认）/ `hard`（新加难集）。
  `TIERB_SET=core|hard|all` 选择；默认仍是 core。
- **指纹不再随任务表全量变化**：`fingerprint` 只把 `selected-tasks` 的 id 编进去，
  `TIERB_SET=core` 的指纹与加难前逐字节相同
  （`01ffd7c416a937300db69621f7cdebda00e52ba60831ff12d7d562116e8c7c2e`），旧基线不作废。
- hard 集 5 个任务，都是多步 + 需要核对，oracle 逐字节/退出码：
  - `H1-common-id`：三文件交集（多文件读）。
  - `H2-join-totals`：两表 join + 聚合并按名字排序输出（多文件 + 派生结果）。
  - `H3-fix-accumulator`：嵌套循环累加 bug（诊断 + 局部修复）。
  - `H4-insert-exact`：指定行后插一行、其余字节不变（精确编辑）。
  - `H5-rebuild-stale`：产物过期，必须用脚本重建而不是手改（多步 + 遵守约束）。
- 每个任务带 `:solve` 参考解，只给自检用，不参与判分。
- `TIERB_SELFTEST=1`：不建树、不调模型，验证「未解必须不过」+「参考解必须过」。

自检与冒烟（2026-11-04 实跑）：

```
TIERB_SELFTEST=1 sbcl --non-interactive --load dev/eval/tier-b.lisp
→ SELFTEST: hard=5 failures=0

TIERB_DRY_RUN=1 … → fingerprint=01ffd7c4…（core，与加难前一致）
TIERB_SET=hard TIERB_DRY_RUN=1 … → 4fc0fe36…（新指纹）
TIERB_SET=all  TIERB_DRY_RUN=1 … → 9329ef48…
```

## 2. 待做（需要真模型）

1. 用 deepseek-flash 跑 hard 集，3 次重复（15 回合），记录 JSONL。
2. 判定：
   - hard 集 pass@1 在 **40–80%** → 有区分度，进标定基线；
   - **> 80%** → 继续加难（再加 3 个多步任务：跨文件一致、按测试修 bug、约束下的重构）；
   - **< 40%** → 检查是不是任务不可解/oracle 过严，先修 oracle 再说。
3. 把真实失败案例补进 hard 集（每轮 +3 个，来自实际跑挂的任务），替换掉编造的题。
4. 定下「core 是否并入 hard」的时点：只有 hard 稳定且有区分度后，才更新 P2 的判据
   口径并归档本任务。

## 3. 验收

- hard 集 5 任务 × 3 次跑完，JSONL 落盘、指纹可复算；
- pass@1 落在 40–80%，两次跑的任务级结果一致（允许 1 个 flake）；
- 结论写进 [eikonal.harness/docs/action-space-modes-plan.md](../../../eikonal.harness/docs/action-space-modes-plan.md)
  §10.4b 的后续段与 [status.md](../status.md) §4；
- 不改 core 的 15 个任务，不动默认指纹。

## 4. 不做

- 不把 Tier B 当发布门禁（贵、慢、不可复现，见 platform-introspection-plan §6.4）；
- 不拿模型自述当通过标准；
- 不为提高区分度把 oracle 改成主观判断（仍是文件/退出码）。
