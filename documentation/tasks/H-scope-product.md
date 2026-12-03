# H · 范围与产品决策（P0，贯穿）

> 状态：**done**（2026-12-04；H1–H6 全部落地，H2–H4 由作者决定）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§H。
> 本文是该线的任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 目标

把收敛 release 的范围、1.0 口径、harness 形态、安全模型与重建 runbook 定下来；
所有工作线围绕唯一的验收场景，不围绕检查数。

## 2. 任务

- [x] H1 冻结：收敛 release 完成前，不加新功能/包/系统。
- [x] H2 1.0 范围：写清「编辑、document、chat、agent、包系统」各自到什么程度算
      1.0；不做的写「不做」。
- [x] H3 harness 形态：in-process 还是 child/supervisor？决定 B5/B7 的做法。
- [x] H4 安全模型：可信本地用户 + 自改；写进文档，并让默认配置与它一致。
- [x] H5 bus factor：写一份「从零重建」runbook：依赖、启动、恢复、常见故障。
- [x] H6 唯一验收场景：第 0 节那段；所有工作线围绕它，不围绕检查数。

## 3. 完成判据

一条命令能回答「这版能不能用」；三个月后能按 runbook 重建。

## 4. 结果（2026-12-03，H1/H6 部分）

**H1 范围冻结**：冻结写在 [roadmap](../roadmap.md) §4（不加新功能/包/系统/语言），
并落到 `AGENTS.md` §0.2「范围冻结」——agent 加东西前必须先改 roadmap 与队列。本轮
之后的新增（B9 inbox、E6 修复、G 文档）都是收口，没有新增系统或包。

**H6 唯一验收场景**：[roadmap](../roadmap.md) §0 的九步场景即唯一验收场景；
`documentation/tasks/README.md` §1 与各线任务文件都引用它，不再另写一套。

**仍未做**：H2（1.0 范围）、H3（harness 形态：in-process vs child/supervisor）、
H4（安全模型：可信本地用户 + 自改）、H5（从零重建 runbook）——这三项是产品/
架构决定，需要作者拍板，agent 不代替。

## 5. 结果（2026-12-04，H5）

新增 [runbook.md](../runbook.md)：外部前提（SBCL 2.6/Linux、Quicklisp、SDL2、
同级三仓）、首次构建（`EIKONAL_RUN=0 ./run.sh`，`dev/fresh-checkout.sh` 33s
复核）、启动矩阵（含 `--core` 只给 headless）、验证命令、crash-only 恢复
（autosave/`recover-autosave`/`autosave-drill`/`repair-stale-turns`/
`restart-last-turn`）、常见故障、升级/回滚锁点、状态目录、一页检查表。

**H5 的边界**：runbook 以本机 2026-12 的事实为准；没有在全新物理机上从头走过
一遍（`dev/fresh-checkout.sh` 是临时的同机干净目录，不是新机器）。H2–H4 仍待
作者拍板。

## 6. 决策 brief（2026-12-04）

H2–H4 的选项、影响、推荐已整理成 [decisions-needed.md](../decisions-needed.md)：
1.0 范围表与四问、harness 三选一、安全模型 A/B、以及「决定后解锁什么」。
**没有替作者做决定**；作者勾选后写回本文件 H2–H4，B6/B7/F3 即可继续。

## 7. 结果（2026-12-04，H2–H4 决定）

作者已定：

- **H2**：Q2.1 = **A 窄**（核心可用，六包按需）；Q2.2 = knowledge **运行时依赖**；
  Q2.3 = **保留 minimal**；Q2.4 = **不考虑 0.8→1.0 API 兼容**。
- **H3**：**A in-process**；subagent/workflow 允许 in-process。
- **H4**：**A 可信本地 + 自改**；默认打开；`lisp-eval` 默认 **worker**；包安装
  **信任本地**（不要求签名）。

已落地的直接改动：`eval-form` 默认从 `:child` 改为 `:worker`（agent/human 一致），
文档同步；B6/B7/F3 的决策前提已满足，可按此继续。
