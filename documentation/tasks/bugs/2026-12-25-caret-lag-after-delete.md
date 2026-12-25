# 2026-12-25 连续删除后方向键卡顿

- 状态：instrumenting（两处已确认慢点已落源码：命令边界整帧重画、每次 layout 多次全文档号编扫描；待用户重启确认）
- 用户报告：eikonal 刚启动时光标顺畅，稍微操作两下后开始卡顿。补充：不是滚动，用方向键也会卡顿；情况出现在连续用 `C-M-backspace` 删除内容之后。另：eikonal 自己的聊天/agent 跑着时也会卡（另一条，见下）。后续要求继续优化。
- 目标运行态：冷启动真实窗口，`derivations.eikon`（1629 节点，公式多），用户字体 HarmonyOS Sans SC、主题 eikonal-default、UI scale 0.7。报告时（09:11）eikonal 聊天会话的 agent 在 09:00–09:16 之间空闲，09:16 才有新回合，因此本症状不是聊天 agent 占用。
- 目标身份：`boot-4007149682-D30005`（09:07:57 启动的 worker）；检查时活窗文档 revision 51–270、undo depth 最高 234。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 滚动时露出带重绘慢 | 离屏 derivations：光标在视口内 1–2ms/步；带动滚动后 10–40ms/步 | 真问题，但用户明确说不是滚动；另案 | 不并入本条 |
| 2 | 连续删除留下持久的光标重画状态（history/decorations/layout 退化） | 离屏直接调用退格/删词/删整行，20–80 次；之后 direct caret repaint 0–3ms、down 1–5ms、0 次整块 refresh | 排除：没有持久的画光标退化 | — |
| 3 | 删除命令本身慢，连续按键造成输入积压，后面的方向键排队 | 直接退格 20–120ms/键（`.scratch/probe-backspace-direct.out`）；真实 SDL 20 键 burst 1526–1891ms；命令剖析还看到编辑命令后的整帧重画（`.scratch/probe-keys-profile-backspace.out`） | 复现：编辑命令每键约 20–200ms；命令边界还白跑一次整帧 redisplay | 已改命令边界；真实根因继续看 layout |
| 4 | 聊天/agent 线程占用导致卡顿 | 活窗同一光标重画：chat IDLE 0.6ms/次，chat RUNNING 20–30ms/次 | 真问题，属于另一条；用户确认“其实都有” | 另立账 |
| 5 | 号编被重复计算：`%TYPESET-DOCUMENT`、标题 label map、公式 label map 各扫全文档，公式/标题 display context 还逐节点再扫 | 缓存前 CPU 采样：30 次直接退格 977 样本/0.4885s；`%NUMBERING-FROM-NODES` 45.5% total；公式 label map 38.1%、标题 label map 17.7%；`eikon-equation-display-context` 每个公式都调 `document-numbering` | 确认：每次 layout 至少 3 次全文档 walk，display context 逐节点再 walk | 已加 structure epoch + `document-numbering` 缓存；label map 接收已算编号 |

## 现场

- `dev/probes/check-status-line.lisp` 增加一条契约：文档编辑命令（backspace/insert/kill-whole-line）也抑制命令边界的整帧重画。父提交该谓词返回 NIL，HEAD 返回 T。
- 离屏复现脚本与输出在 `.scratch/`：
  - `probe-backspace-direct-global-numbering-cache.out`：节点 82 偏移 250，20 次直接退格；删除 132/9/9/… ms，稳态 6–14ms；之后 local 0–1ms、down 1–3ms，refresh 0。
  - `probe-backspace-direct-gc.out`：同一场景逐键 GC 采样：首键 GC 15ms，个别 6–7ms，其余 0；偶发 84–90ms 尖刺未完全归因。
  - `probe-keys-profile-backspace-numbering-cache.out`：真实 SDL 20 个 backspace：delete burst 698ms（原始 1526–1891ms；只收命令边界后 1152ms）；单命令多为 6–15ms，首键 139ms，个别 84–90ms；随后 20 个 down 794ms。
  - `probe-keys-profile-mbackspace-numbering-cache.out`：20 个 M-backspace：burst 1142ms；单命令多为 8–17ms，跨块/GC 尖刺 90–246ms。
  - `probe-delete-lag-numbering-cache.out`：节点 201 起 40 次删整行；15–66ms/次（个别 184ms），删整行每键推进结构 epoch，编号和段落都要重排。
  - `backspace-profile-flat.txt`：30 次直接退格 392 样本/0.196s（缓存前 977/0.4885s）；`%NUMBERING-FROM-NODES` 不再在前列，主要剩 AA 渲染（`%AA-UPDATE-STATE`、path iterator、`FILL-IMAGE-MASK`）与 box 克隆。
- 新单测：
  - `code/document/test/nested-edit.lisp`：结构 epoch 只被 block/inline-object splice 推进；文本 run / 换行编辑不动；undo 与 inline-object 增删也推进。
  - `code/typesetting/test/numbering.lisp`：文本编辑复用同一 numbering；插标题/换标题级别失效重算；含 `:include` 的页面不缓存。
- 已跑：`make test-fast` 539 项、`make typesetting-test` 6461 项、`make test` 388 项、`check-status-line` 13/0、`check-backspace-band-repaint` 6/0。另两条不经过本次路径的离屏探针仍红：`check-chat-input-three-lines` 出现 SBCL 内部 `Problem forcing cache flushes`，`check-chat-composer-collapse` 2 项失败，未归因于本次改动。

## 结论

- 根因：连续删除后卡顿不是删除后光标局域重画退化了。是 (1) 编辑命令已经重画变了的行带，命令边界又整帧 `REDISPLAY-FRAME-PANES`；(2) 每次 layout 重算 `DOCUMENT-NUMBERING`，标题/公式 label map、公式/标题 display context 又各自重算，公式越多 walk 越多。连续按键时删除命令 20–200ms/键，SDL 键队列积压，后面的方向键排队，表现成“删完之后方向键都卡”。
- 改法（已落源码，提交 `a16bf9b4`、`a057ad66`）：编辑命令抑制命令边界整帧重画，`%DOCUMENT-EDITOR-AFTER-EDIT` 自己刷编辑器底栏；document 增 `document-structure-epoch`，`document-numbering` 按 `(document, sections, equations, epoch)` 缓存（`:include` 页面不缓存）；排版把已算的 numbering 传给标题/公式 label map。
- 效果：离屏真实 20 键退格 burst 1526–1891ms（原始）/1152ms（只收命令边界）→ 698ms；直接退格稳态 20–31ms → 6–14ms；30 次退格 CPU 采样 977→392 样本，主要剩 AA 渲染。
- 仍未修 / 观察：整行删块每键仍 15–66ms（结构变，要重排）；偶发 84–90ms 尖刺（GC 采样里可见 6–15ms 的小停，但尖刺未完全归因）；首键 130–150ms 是首次 layout/缓存冷启动。滚动带 10–40ms/步、聊天/agent 运行时 20–30ms/次是另两条。
- 未走 `editor {op:"finish"}` / `verify`：本会话从外部 socket 检查，未在 eikonal 自开发回合里收口。用户重启加载 `a057ad66` 后按实际命令复测（典型退格应 6–14ms）；若整行删除仍卡，继续看结构变下的 layout/paint。
