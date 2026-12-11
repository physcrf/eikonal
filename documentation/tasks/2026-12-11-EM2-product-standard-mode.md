# EM2 产品标准模式：面向文档的 eikonal 默认对话

状态：**design（占位，未开工）**（2026-12-11）；拥有文件：本文件（规划期）。
**本文件只占位；不实现，不先于 EM1 开工。**

## 0. 为什么另立

- EM1 修的是「agent 修 eikonal」的自开发环路：活 image、GUI 复现、父红/头绿、
  自托管安全。它的 prompt/工具面/验收都围绕这些。
- eikonal 的产品用户不是每天修编辑器：他们打开 `.eikon` / `.md`，让对话改当前页、
  写一段文字、推一个公式、整理一份笔记。当前 `:standard` 仍是 DSH 的 coding agent
  形状，默认把 bash/git/仓库巡检当一等公民；对文档工作这是噪声，也是危险。
- persona（writing / math / mathematician / theoretical-physicist / research）现在只是
  身份前缀；工具面、完成定义、上下文仍是同一套。EM2 要把「产品标准模式」从身份前缀
  变成一套真正的 document-first 模式。

## 1. 目标与不变量

**目标**

1. 给产品用户一个默认对话模式：当前页 / 选区 / buffer 是主上下文，编辑走 document
   transaction，公式走 Eikon math / LaTeX，保存与撤销可核对。
2. 默认不把 bash / git / 仓库巡检当第一选择；需要时再显式开。
3. 复用 EM1 的 mode prompt 机制与 preset 组合，不新开树、不 fork harness。

**不变量**

- 不先于 EM1：EM1 的 mode prompt/identity/evidence seam 是 EM2 的地基。
- persona 仍管「声音」，mode 管「工具、上下文、完成定义」；两者不互相复制。
- 不删自开发工具；`EM1`/dev 模式仍可用，只是不再是产品默认。
- 不把「文档模式」做成只读；编辑必须能落盘、能撤销、能看见 revision。
- 不新增门禁；评测仍是按需证据。

## 2. 切片（占位，开窗时再细化）

### P0 文档上下文

- 一段 `eikonal:document-context`：当前 buffer/page/选区/未保存状态/模式（source vs
  document）/光标所在块，按回合装配。
- 读文件优先走 `editor {op:"read-file"}`（打开中的 buffer 优先），不是 shell `cat`。
- 不再把 `pwd`/git status/pins 放进产品模式的 turn prompt。

### P1 文档工具路由

- 默认工具面：`editor`（read/state/records）、`editor-act`（edit/undo/redo/input）、
  `editor-present`、`read_image`；`lisp-*` 只在用户显式进入开发模式时给。
- 编辑必须走 document transaction；整页替换/块编辑/公式编辑各有 owner。
- bash/git 默认隐藏；用户明确要求「跑命令/看仓库」时再开。

### P2 完成定义

- 「改好了」= 页面/缓冲区真的变了、能撤销、能保存；公式要能渲染。
- UI/版面类改动才要截图/真窗证据；纯文本编辑不要用「父红/头绿」这套。
- 不把 offscreen 探针绿当成用户可见的完成。

### P3 公式与写作

- 数学 persona 与文档模式组合：公式用 `$...$` / `$$...$$`，写回 document 节点；
  渲染失败要报出来，不静默。
- 写作：只改被要求的段落，保留作者术语；改动列表 + 结果。

### P4 评测与默认

- 文档任务集：改一段、插入公式、重排列表、跨块替换、保存/撤销、读图。
- 与当前 `:standard` 对比：完成率、无谓 bash 调用、错误文件、撤销/保存失败。
- 决定：产品默认是否切到 `:document`；`:standard` 是否成为开发模式。

## 3. 约束

- 不在 EM1 完成前开工；EM2 的 prompt 机制直接复用 EM1 的 mode section。
- 不把产品模式做成「只会聊天」：编辑、保存、撤销必须完整。
- 不隐藏用户需要的工具；只是默认不推荐。
- 不新增门禁；文档任务评测不进 `make test`。

## 4. 新会话 brief

只带这一页。先读 EM1 任务书与 `code/chat/harness/harness-mode-prompt.lisp`（EM1 落地后），
再读 `documentation/chat.md` 的 persona 与 action-space 两节。先做 P0 的上下文段，
用一条「改当前段」的活窗任务验证，不要先改默认。

## 5. 结果（待填）

- 未开工。
