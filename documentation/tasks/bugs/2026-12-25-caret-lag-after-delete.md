# 2026-12-25 连续删除后方向键卡顿

- 状态：instrumenting（命令边界白重画已收掉；每次编辑的 layout 号编仍是慢点）
- 用户报告：eikonal 刚启动时光标顺畅，稍微操作两下后开始卡顿。补充：不是滚动，用方向键也会卡顿；情况出现在连续用 `C-M-backspace` 删除内容之后。另：eikonal 自己的聊天/agent 跑着时也会卡（另一条，见下）。
- 目标运行态：冷启动真实窗口，`derivations.eikon`（1629 节点，公式多），用户字体 HarmonyOS Sans SC、主题 eikonal-default、UI scale 0.7。报告时（09:11）eikonal 聊天会话的 agent 在 09:00–09:16 之间空闲，09:16 才有新回合，因此本症状不是聊天 agent 占用。
- 目标身份：`boot-4007149682-D30005`（09:07:57 启动的 worker）；检查时活窗文档 revision 51–270、undo depth 最高 234。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 滚动时露出带重绘慢 | 离屏 derivations：光标在视口内 1–2ms/步；带动滚动后 10–40ms/步 | 真问题，但用户明确说不是滚动；另案 | 不并入本条 |
| 2 | 连续删除留下持久的光标重画状态（history/decorations/layout 退化） | 离屏直接调用退格/删词/删整行，20–80 次；之后 direct caret repaint 0–3ms、down 1–5ms、0 次整块 refresh | 排除：没有持久的画光标退化 | — |
| 3 | 删除命令本身慢，连续按键造成输入积压，后面的方向键排队 | 直接退格 20–120ms/键（离屏 `.scratch/probe-backspace-direct.out`）；真实 SDL 20 键 burst 1526–1891ms；命令剖析还看到编辑命令后的整帧重画（`.scratch/probe-keys-profile-backspace.out`） | 复现：编辑命令每键约 20–200ms；只改模型时中间帧被合并，但命令边界还白跑一次整帧 redisplay | 已改命令边界；真实根因继续看 layout |
| 4 | 聊天/agent 线程占用导致卡顿 | 活窗同一光标重画：chat IDLE 0.6ms/次，chat RUNNING 20–30ms/次 | 真问题，属于另一条；用户确认“其实都有” | 另立账 |

## 现场

- `dev/probes/check-status-line.lisp` 增加一条契约：文档编辑命令（backspace/insert/kill-whole-line）也抑制命令边界的整帧重画。父提交该谓词返回 NIL，HEAD 返回 T。
- 离屏复现脚本与输出在 `.scratch/`：
  - `probe-backspace-direct.out`：节点 82 偏移 250，20 次直接退格；删除 122/22/31/… ms，之后 local 0–1ms、down 0–3ms，refresh 0。
  - `probe-delete-lag-generic.out`：节点 201 起 40 次删整行；删除 30–195ms，之后 local 0–3ms、down 1–5ms，refresh 0。
  - `probe-real-keys-mid-backspace.out`：真实 SDL 20 个 backspace：1526ms；随后 20 个 down：863ms。
  - `probe-keys-profile-backspace.out`（改前）与 `probe-keys-profile-backspace-after.out`（改后）：
    20 个 backspace 的 delete burst 1589ms → 1152ms；单命令仍 20–117ms。
  - `backspace-profile-flat.txt`：30 次退格的 CPU 采样 942 个，`EIKONAL.TYPESETTING::%NUMBERING-FROM-NODES` 占 41.9%（自我 3.6%）；`typeset-numbered-equation-p`、`formula-style-keyword` 也在其中。
- 已跑：`check-status-line`（13 项，0 失败）、`check-backspace-band-repaint`（6 项，0 失败）、`check-key-repeat-coalesce`（12 项，0 失败）、`check-backspace-heading-start`（6 项，0 失败）。

## 结论

- 根因（已确认部分）：每次文本编辑都会重建版面；`%TYPESET-DOCUMENT` 每次都调用 `DOCUMENT-NUMBERING`，对整篇 1600+ 节点做一次 heading/equation 编号扫描，再叠加段落 layout / 数学轮廓绘制。单次退格实测 20–120ms，连续删除时键事件积压，方向键排在后面，所以表现成“删完之后方向键都卡”。不是删除后光标本身的局域重画变慢。
- 改法（已落源码）：`command-inhibits-frame-redisplay-p` 加入文档编辑命令；`%DOCUMENT-EDITOR-AFTER-EDIT` 自己刷新编辑器底栏（只对编辑区窗格）。这样编辑命令不再在命令边界重跑一次整帧重画。离屏 20 键退格 burst 1589→1152ms，方向键命令本身没有变化。
- 仍未修：layout 的全文档号编扫描。下一步应把 `DOCUMENT-NUMBERING` 的结果按“标题/公式结构未变”跨编辑复用（或把号编与段落分组合并成一次 walk），再量 20 键删除的 p50/p95。`backspace-profile-flat.txt` 是入口。
- 未走 `editor {op:"finish"}` / `verify`：本会话从外部 socket 检查，未在 eikonal 自开发回合里收口。L3 真实窗口确认需重启加载新源码后由用户复测。
