# Postmortem 0001：输入框圆角 8 轮——绿探针与错目标

> 状态：流程已收敛；圆角修复（`c7f33df1`）的冷启动真窗目视仍待用户确认。
> 参考 DSH postmortem 0003 的同一类教训：agent 改了源码，却没有验证用户正在用的
> 那个运行态。

## 摘要

2026-12-11 12:24–13:47，输入框卡片圆角连续 8 个提交（`40a18a70..b8972046`），用户至少
报了 5 次；离屏探针多次全绿，屏幕上的弧仍然断。最后的结构修复 `c7f33df1` 把输入区
整体内缩、让弧不再落进输入窗格矩形，才停止“追着补画”。

这不是单个画法错误，而是修复环路的三个缺口同时出现：

1. **验的不是用户的状态**：热装载 image / 离屏 frame 都不是用户重启后的冷启动窗口；
2. **探针不能红**：3×3 宽容窗把缺像素顶绿，理想环又是按实现自己的几何算的；
3. **没有独立验收**：builder 自己说绿，用户成了测试机；每个猜测都直接落成 `fix` 提交。

## 时间线

| 时间 | 提交 | 假设/动作 | 结果 |
| :--- | :--- | :--- | :--- |
| 12:24 | `40a18a70` | 装饰 pass 裁剪区并上整条环 | 探针 7/0；用户再报 |
| 12:43 | `437efcb1` | 装饰不再裁剪 | 探针 9/0；提交自述“真窗那一幕离屏复现不出来” |
| 13:04 | `234ee445` | 任务条先画，装饰最后落笔 | 探针 11/0；提交自述“探针证明不了红→绿” |
| 13:27 | `83010279` | 只加“边框墨是常量墨”检查 | 仍绿；开始怀疑呈现环节 |
| 13:32 | `9e0903cd` | 输入窗格重绘后补装饰；探针加 strict + 第三幕 | 真红过（角缺 4 像素），第一次有真 repro |
| 13:37 | `923fcfa2` | 挂 handle-repaint + 滚条/视图口 | 探针复现不到，自述“把挂载点去掉仍绿” |
| 13:42 | `81c3c2f3` | 视图口 handle-repaint 也补 | 用户：“重启之后又断了” |
| 13:47 | `b8972046` | composer region 高 0 时按 card-height 算 | 探针里环矩形不变，未覆盖修复分支 |
| 之后 | `c7f33df1` | 输入区整体内缩，弧与矩形不重叠 | 去掉追画，结构上不再依赖落笔顺序 |

## 根因

**表面根因**：卡片外圈弧比输入区内沿还往里拐 `半径 × (1 - 1/√2)`（半径 8 时约 2.3px）。
输入窗格每次打字/光标闪动重画自己的矩形，落在矩形里的那半段弧被擦白；下面两个弧不在
文字行带里，所以只有上面两个角断。

**为什么修了 8 轮**：

- 探针的“理想环”和实现用同一套 Bresenham，几何同源；它只能证明实现符合自己的模型。
- `PIXEL-DARKENED-P` 先看 3×3 邻域，缺的弧被旁边的直边顶绿；连续 5 次报告都全绿。
- 热装载 image 的 composer region 已被别的布局过程改成非零；冷启动是 0。两种运行态
  回答同一个探针，却不是同一个目标。
- 每轮换一个假设并加一个 `:after` 钩子，重画路径是开放集合（document surface、光标、
  滚条合成），补不完；没有“两次不中就停手打点”的止损点。
- 每个假设都直接提交成 `fix`，没有先在一个可复现的失败态上确认红。

## 已加的 guardrail

- `AGENTS.md`「修复环路」与 `documentation/debugging.md` §4.1：L1 离屏 / L2 热装载 /
  L3 冷启动活窗；启动/布局/重绘只认 L3；探针必须在父提交上红；两次不中停手；
  重绘问题优先收所有权。
- 轮首 eikonal surface：UI 行要求重启态在重启后复现；Finishing 3 行清单要求
  `editor {op:"finish"}` 的证据字段。
- `editor {op:"scene"}`：image mode/id/hot/drift/loads + window/layout/focus +
  pane rects + composer ring/inner/region/expanded/task-bar；轮首也显示 `Image:` 行。
- `editor {op:"finish"}`：缺 level/复现/修前/修后/父提交红/HEAD 绿/截图直接
  `NOT ACCEPTED`；ui/startup/repaint 要 L3 + restarted + 真窗截图。
- `editor {op:"verify"}`：把完整 claim 变成 fresh-context 只读 verifier prompt，
  交给 `subagent`；verifier 必须给 `VERDICT: PASS|FAIL`。
- `run-probe` 描述写明离屏不能复现冷启动/布局/重绘；`finish-check.sh` 的 claim 行
  会对“fix 但自述未在真实窗口验证”的提交提醒。
- 回归：`dev/probes/check-scene-finish.lisp` 17/0。

## 教训

- **运行态身份必须是模型可见的事实**，不能靠 agent 猜“现在是热装载还是冷启动”。
- **验收目标必须是用户正在用的那个窗口/进程**；替换的 image、离屏 frame、另一个端口
  都不算。
- **探针要能为报告的机制而红**；两边都绿只是不变量。
- **builder 不能是唯一的判官**；至少让一个看不见补丁理由的 fresh context 复验。
- **不要把用户当测试机**；agent 先跑 L3，再请用户看。

## 未完成

- `c7f33df1` 的冷启动真窗目视仍待确认（该文件含 `DEFCLASS`，热装载被拒，需重启）。
- verifier 现在有 `editor {op:"verify"}`（prompt）与 `editor-act {op:"verify-run"}`（spawn
  子代理）；子代理的 tool-filter 是严格只读（read/grep/glob/read_image/editor/run-probe/
  lisp-inspect，不含 `editor-act`），live key input 由父代理做，verifier 把无法复核的
  项写进 `CANNOT_CHECK`。更细的 per-op verifier surface 仍可以以后再做。
- `editor {op:"paint-trace"}`（最后落笔者）还没做；这次靠人读代码定位，应该做成工具。
- `check-action-space-lists` 仍是红的（runtime-dev 22 vs 期望 21，`a284ffb4` 加
  `eval` 后未更新），与本次无关，需单独记账。
