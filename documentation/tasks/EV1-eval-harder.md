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
- 第二轮再加 2 个（2026-11-04，同样跑自检后上模型）：
  - `H6-percentile-spec`：按文字规格实现 numpy 式线性插值分位数（隐藏数值 oracle）。
  - `H7-config-refactor`：把硬编码常量抽到新 config.py，两个模块改导入、行为不变
    （结构断言 + 行为断言）。
- 每个任务带 `:solve` 参考解，只给自检用，不参与判分。
- `TIERB_SELFTEST=1`：不建树、不调模型，验证「未解必须不过」+「参考解必须过」。

自检与冒烟（2026-11-04 实跑）：

```
TIERB_SELFTEST=1 sbcl --non-interactive --load dev/eval/tier-b.lisp
→ SELFTEST: hard=7 failures=0

TIERB_DRY_RUN=1 … → fingerprint=01ffd7c4…（core，与加难前一致）
TIERB_SET=hard TIERB_DRY_RUN=1 … → 4fc0fe36…（5 任务时的指纹；加 H6/H7 后会变）
TIERB_SET=all  TIERB_DRY_RUN=1 … → 9329ef48…（同上）
```

## 1.5 标定结果：仍然饱和（2026-11-04）

`TIERB_SET=hard`、deepseek-flash、`TIERB_REPEATS=1` 各跑一轮：

| 轮次 | 任务 | 结果 | 耗时 |
| --- | --- | --- | --- |
| 第一轮 | H1–H5 | **5/5** | 5.7–9.1s/任务 |
| 第二轮 | H6–H7 | **2/2** | 10.5s / 11.9s |

结论：这 7 个合成任务对 deepseek-flash **仍在能力范围内**，没有区分度。加难要继续，
但方向不是「再编几个同类题」——那只会重复饱和。可选路线（按性价比）：

1. **真实失败案例**（首选）：从 `~/.eikonal.d/chats` 的历史会话里找实际跑挂的回合，
   把当时的工作区重建成任务。plan §6.4 原本就要求这样做。
2. **长程任务**：单任务需要 > 20–30 个工具回合（多文件、要反复验证），考的是 agent
   循环而不是单点代码能力。
3. **换更弱模型**做对照：同一套任务在弱模型上出区分度，也能验证「工具/动作空间有用」，
   但回答不了「当前模型上 P2 是否有改善」。

## 2. 待做

1. ~~用 deepseek-flash 跑 hard 集~~：已完成 1 次重复（7/7，见 §1.5）；**3 次重复**
   还没跑（要 21 回合才够判稳定性）。
2. 按 §1.5 的三条路线选一条继续加难——**首选真实失败案例**（每轮 +3 个，替换编造题）。
3. 判定口径不变：
   - pass@1 在 **40–80%** → 有区分度，进标定基线；
   - **> 80%** → 继续换题型，不要重复加同类题；
   - **< 40%** → 先查是不是任务不可解/oracle 过严。
4. 定下「core 是否并入 hard」的时点：只有 hard 稳定且有区分度后，才更新 P2 的判据
   口径并归档本任务。

## 3. 验收

- hard 集 3 次重复跑完，JSONL 落盘、指纹可复算；
- pass@1 落在 40–80%，两次跑的任务级结果一致（允许 1 个 flake）；
- 结论写进 [eikonal.harness/docs/action-space-modes-plan.md](../../../eikonal.harness/docs/action-space-modes-plan.md)
  §10.4b 的后续段与 [status.md](../status.md) §4；
- 不改 core 的 15 个任务，不动默认指纹。

## 4. 不做

- 不把 Tier B 当发布门禁（贵、慢、不可复现，见 platform-introspection-plan §6.4）；
- 不拿模型自述当通过标准；
- 不为提高区分度把 oracle 改成主观判断（仍是文件/退出码）。
