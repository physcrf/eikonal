# G · 验证方式与文档（P2，贯穿）

> 状态：**in-progress**（2026-12-03；G1/G2/G8 已落地，G3–G7 未做）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§G。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

eikonal 已写明不设门禁；harness 的 README / `ci-test.sh` 仍写
「The full run is the gate」；页面别名改动证明测试全绿也会漏真实语料。

## 2. 目标

两套哲学说清楚；验证靠使用、扫描、红队，而不是关卡。

## 3. 任务

- [x] G1 no-gates 分仓：eikonal 编辑器不设门禁；harness 是库，保留全量套件但改叫
      probe/evidence；两边文档统一。
- [x] G2 消费者扫描：API/格式变更后 `grep` 所有同级仓旧名字；写进 AGENTS 的变更
      清单，不是门禁。
- [ ] G3 真实语料 smoke：20 个 knowledge 页面 + 6 个包各一个真实页面；使用仪式。
- [ ] G4 红队：另一个 agent 在活窗口里专门试着弄坏它（死循环、坏页面、超长文件、
      注入文本），报告，不阻断。
- [ ] G5 soak：30–60 分钟连续打字/聊天/开 50 个 buffer；看内存/fd/线程。
- [ ] G6 restore drill：季度一次，测「从坏 image 回到可用」几分钟。
- [ ] G7 文档瘦身：`status.md` / `systems.md` / API 数字生成；历史进 git；不再用
      手写计数当证明。
- [x] G8 提交诚实：写实际动作（编译/加载/窗口试用/未跑），不写「make test 绿」。

## 4. 完成判据

不知道任何检查名，也能用 20 分钟判断「这版能不能用」。

## 5. 结果（2026-12-03，G1/G2/G8 部分）

**G1**：`eikonal.harness/README.md` 的「加载与验证」新增「验证哲学」段：全量套件是
证据/探针，不是合并门禁；`tools/ci-test.sh` 头注释从「The full run is the gate」
改成「evidence probe, not a merge gate」，行为不变（仍只重试 `terminal-bash` 的
PTY flake）。`documentation/no-gates.md` §1 同步补一句：harness 同口径，并更新
`check-eikon-include` 的「长期红」历史例子（E6 已修绿）。

**G2**：`AGENTS.md` 新增 §0.2「消费者扫描」清单：页面方言
`tools/check-page-dialect.py`、跨仓 `tools/check-doc-links.py --root ..`、
旧符号 `grep -rn` 与 `tools/migrate-page-dialect.py`；不是门禁，是提交前的扫描动作。

**G8**：提交诚实已在 `AGENTS.md`「提交与验收」与 `no-gates.md` §5 定死（写实际动作、
未跑直说、虚报比不跑更糟），本轮提交按此执行。

**仍未做**：G3 真实语料 smoke 仪式（A6 的 headless 20 页可复用）、G4 红队、
G5 soak、G6 restore drill、G7 文档瘦身/计数生成。
