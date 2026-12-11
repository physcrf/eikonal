# EM2 产品标准模式：面向文档的 eikonal 默认对话

状态：**completed（带偏差，2026-12-12）**；拥有文件：本文件、`documentation/tasks/README.md`、
`documentation/README.md`（只登记）。P0/P1/P2/P3/P4 都有实现与证据；偏差是产品默认
没有切到 `:document`、按页面自动切档 v1 不做、worktree/仓库状态仍留在 dev 的 turn
prompt 里。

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

## 5. 结果

### 总览（2026-12-12）

| 切片 | 结果 | 证据 |
| :--- | :--- | :--- |
| P0 文档上下文 | `eikonal:document-context` 只在 `.md`/`.eikon`/tree 页装配（mode/rev/选区/块，600 字符，按回合缓存） | `check-document-context` 10/0；`check-document-context-live` 9/0（真 bridge + 真 SDL 选区） |
| P1 工具路由 | `:document` 档 3 个 editor 工具；bash/write/edit/apply_patch/pty 藏掉；文档 prompt + 文档 persona | `check-document-mode` 9/0；`check-action-space-lists` 全过 |
| P2 编辑/撤销 | `paragraph-edit` 真模型通过；一次编辑一个 undo 步、旧文本可恢复 | `paragraph-edit` 17 calls / 30.5k；`check-document-undo-live` 7/0 |
| P3 公式/写作 | 公式节点插入 + 写作改写都通过；修复 command-failed 条件类 | `formula-append` 64 calls / 70.6k；`write-rewrite` 18 calls / 34.2k |
| P4 任务集/对比 | 跨块替换、读图、列表重排都通过；文档档约为 editor-act 一半成本；结构命令 undo 修复 | `cross-block-replace` 21 / 31.0k；`read-image` 5 / 22.4k；`reorder-list` 59 / 88.1k；对比表见下 |

决定：全局默认仍是 `:editor-act`（开发 checkout），产品文档工作用
`EIKONAL_CHAT_MODE=document`；按页面自动切档需要按回合换动作空间，v1 不做。



### P3 写作任务（2026-12-12）

fixture `dev/agent-eval/document/write-rewrite/`：段落
“We utilize a variety of methods in order to analyze the data.”，任务是改成
“use … to …”、其余不动并保存；check 要求盘上含 direct 句子、不含 `utilize` /
`in order to`。

实跑（`:document`，deepseek-flash）：completed，**18 calls / 19 steps / 34,198
tokens / 28.9s**；工具只有 read/grep/editor/editor-act（无 shell/lisp），
revision 0→1，保存成功，check 通过。document 档的 writing persona 生效，回答只
改了要求的两个词、明确说「nothing else touched」。

### P4 列表重排任务 + block-move undo 修复（2026-12-12）

fixture `dev/agent-eval/document/reorder-list/`：两个 `block-page :list-item`，
任务是把 Second item 移到 First item 前面、文本不变、一个事务、保存；check 比较
两行的先后。

实跑（`:document`，deepseek-flash）：completed，**59 calls / 57 steps / 88,086
tokens / 153.2s**；模型用 `block-move-down` + `save-buffer`，盘上顺序正确，check
通过。但它顺手探到并报告了一个真问题：

- `block-move-down` 后 `undo` 两次顺序不变（revision 也不变），同一页里打的字却
  能正常 undo；也就是结构命令没有落进 session 的撤销栈。
- 根因：`move-block-in-document` 直接 `doc:document-replace`，`move-top-level-block`
  没有开 session 事务/盖 session 章；`:undo-group t` 只是命令元数据。
- 修法：`move-top-level-block` 用 `doc:with-document-transaction` +
  `%stamp-session-transaction` + `%session-note-edit` 包住移动。同一个
  `replace-top-level-block` 路径上的标题升降、列表缩进、代码语言也一并修（它现在
  收可选 SESSION，开事务/盖章/记撤销位置）。
- 新探针 `check-block-move-undo-live` 8/0：移动（rev 1）→ 一次 undo 回到原顺序
  （rev 2）→ redo 再换回（rev 3）；再降一级标题（level 2）→ undo 回到 level 1。
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK。

### P4 读图任务（2026-12-12）

fixture `dev/agent-eval/document/read-image/`：`.eikon` 页里嵌一张 64×64 PNG
（红底、蓝圆），任务是不改页面、找到图片文件并用 `read_image` 描述主色与中间形状；
check 要求工具用了 `read_image` 且回答同时出现 red/blue。

实跑（`:document`，deepseek-flash）：completed，**5 calls / 5 steps / 22,396
tokens / 11.7s**，工具 editor×2 / read / glob / **read_image**；回答正确给出红底
蓝圆，页面 revision 仍 0。这补上了 P4 任务集的读图形状，也证明 `:document` 没有把
`read_image` 裁掉。

### P4 跨块替换任务（2026-12-12）

fixture `dev/agent-eval/document/cross-block-replace/`：两段各有一个 `colour`，
任务是把两处都改成 `color`、其余不动、保存；check 要求两处 `color`、无 `colour`。

实跑（`:document`，deepseek-flash）：completed，**21 calls / 19 steps / 30,956
tokens / 48.8s**；工具只有 grep/editor/read/editor-act。模型在一次事务里用两个
range op（block #0 与 #1）完成，revision 0→1、一个 undo 条目、保存，check 通过。
这补上了任务集里的「跨块替换」形状。

### P4 档位对比与默认决定（2026-12-12，单次）

同一条 `paragraph-edit` 任务、同一页面、deepseek-flash，只换动作空间：

| 档 | 结果 | calls | steps | tokens | wall | errors | 工具 |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `:document` | PASS | 17 | 16 | 30,471 | 40.3s | 4 | editor/editor-act/read/grep |
| `:editor-act` | PASS | 34 | 33 | 53,934 | 70.2s | 3 | editor/editor-act/read/grep/**bash×15**/read_image |

- 两档都改对并保存；`:document` 的 calls/tokens 约为一半，且没有 bash/图片工具，
  也没有跑偏到仓库巡检。`:editor-act` 虽然回答里说「no shell」，实际用了 15 次
  bash（探索/查找保存命令），这是产品模式下不想要的。
- **决定**：不改全局默认——这个 checkout 的默认仍是 `:editor-act`（当前用户是开发者，
  自开发回路要 bash/lisp）；产品文档工作用 `EIKONAL_CHAT_MODE=document`。按页面自动
  切档（打开 `.md`/`.eikon` 就进 document）需要按回合换动作空间，v1 不做。
- P4 余项：任务集还只有 edit/formula；reorder list、cross-block replace、read image
  未做；默认切换已按上面的决定记录，不再等更多数据。

### 文档档 persona（2026-12-12）

- 原先部署默认 persona 是 Lisp master（2026-12-11 用户要求，所有页面统一），但
  `:document` 档的 mode prompt 已经是 document assistant；两者叠在一起会自相矛盾。
- 现在 `agent-persona-prefix` 在 agent 的 action-space 是 `:document`、且用户没有
  显式选 persona 时，用 `+document-persona-prefix+`（careful writing and document
  assistant）；开发档仍用部署的 Lisp master，显式 persona 仍优先。
- `check-document-mode` 9/0：prompt 含 document 身份/路由/完成定义、**不含 Lisp
  master**、allow 集 3 个、bash/write/edit/apply_patch 不可见、read/grep/glob 仍留。

### P3 公式任务（2026-12-12）

fixture `dev/agent-eval/document/formula-append/`：页面 `Energy: `，任务是在段落下方
插入一个 display 公式 `E = mc^2` 并保存；check 要求盘上出现 `(math-formula …)` 与
`sup` 节点，而不是字面 `$...$` 文本。

三次跑出来的是一条真实的错误链，每一层都修了：

1. **命令失败信息不可读**：`platform-call-command` 用
   `(error 'command-failed …)`，但该条件类在 `eikonal.editor.base`，platform 包里的
   同名符号没有类 → 模型只看到 `COMMAND-FAILED does not designate a condition class`。
   改成 `eikonal.editor.base:command-failed`。这是 `editor-act call-command` 的通用
   缺陷，不只是公式。
2. **页面没声明 provider**：fixture 的 preamble 只有 `:requires ()`，`math-formula`
   操作符被正确拒绝（“provider eikonal.math”）。给 fixture 加
   `:requires ("eikonal.math")`；模型这次看到了真实原因。
3. **page-set-node 语法**：模型先用 `(seq (var "E") …)`，后来改用页面写回的短形式
   `(math-formula (seq #\E #\= #\m (sup #\c 2)) :style :display :version 1)`。
   document 模式的路由里给了这个形式与 `+N` 插入槽。

最终一次：**completed，64 calls / 48 steps / 70,605 tokens / 109.8s**；工具仍是
editor/editor-act/read/grep/read_image（无 shell/lisp）。页面从 1 个 TEXT 节点变成
TEXT + INLINE-OBJECT(FORMULA)，revision 0→1，`save-buffer` 落盘，check 通过。

### P2/P4 首个端到端文档任务（2026-12-12）

- 新 fixture `dev/agent-eval/document/paragraph-edit/`：页面正文
  “The quick brown fox jumps over the lazy dog.”，任务是把 `lazy` 改成 `sleepy`
  并保存；`check.sh` 要求盘上页面含 `sleepy` 且不含 `lazy`。
- `run-turn.lisp` 加可选 `EM1_PAGE`：在 bridge/回合之前真打开页面，`:document`
  档和 `eikonal:document-context` 因此看到真实文档页。
- 第一次真模型跑（deepseek-flash）：completed，17 calls / 16 steps / 30,471 tokens /
  40.3s；工具只有 `editor` / `editor-act` / `read` / `grep`（无 bash、无 lisp），
  `editor-act {op:"edit"}` 用 `expect_revision: 0` 替换 `lazy→sleepy`，
  `save-buffer` 写回，`check.sh` 通过。4 个 tool error 是 editor 查询 5s 超时，
  模型改用 `where-is C-x C-s` 绕过，不影响结果。
- 这是 P2 完成定义（页面真的变了、保存了）与 P4 任务集的第一个用例。
- P2 的 undo 另用 live 探针验证（`check-document-undo-live` 7/0）：离屏 frame 打开
  `.eikon`，走 `editor-edit-in-frame` 做 `lazy→sleepy`，revision 0→1；用户命令
  `undo` 一次回到 lazy、revision 2；`redo` 回到 sleepy、revision 3。即一个编辑
  确实是一个 undo 步、旧文本可恢复。
- P4 的对比/默认切换仍未做（P3 已有一个公式任务，但写作/数学 persona 的其它形状未覆盖）。

### P1 文档工具路由（2026-12-12，第一片）

- 新动作空间 `:document`（`EIKONAL_CHAT_MODE=document`）：平台工具只给
  `editor` + `editor-present` + `editor-act`（3 个）；`lisp-*` / `run-*` 全部 deny。
- harness 写/执行面：`bash`/`write`/`edit`/`apply_patch`/`pty` 从可见工具面藏掉；
  `read`/`grep`/`glob` 保留（读文件、搜文本无害）。实现是
  `+document-denied-harness-tools+` + `%document-harness-deny`，在 agent 创建后按
  **实际可见名**与 restrict 的 deny 合并，避免 unknown-tool 报错。
- 模式 prompt 整组换掉：身份是「document assistant」，路由是 `editor` 读 +
  `editor-act` 事务编辑/保存/撤销，完成定义是 revision 变化 + 一次 undo + 保存 +
  公式渲染；不再出现 `Route by question type` / 父红头绿。
- 探针 `check-document-mode` 8/0（headless：prompt、allow 集、bash/write/edit/
  apply_patch 不可见、read/grep/glob 仍可见）；`check-action-space-lists` 加
  document 组合断言后仍全过。
- live 验证（`check-document-context-live` 9/0）：bridge 挂上后 `:document` 实际
  注册了 `editor`/`editor-act`/`editor-present`，`bash`/`write`/`edit`/`lisp-eval`
  仍不可见。
- 未做 / 未验：没有把产品默认切到 `:document`；web/jobs/subagent 仍可见；没有在
  真窗里让模型实际改一段做端到端验收。

### P0 文档上下文（2026-12-12，已落地）

- 新文件 `code/chat/harness/harness-document-context.lisp`，在树根注册动态段
  `eikonal:document-context`（order 10160，紧跟 `eikonal:runtime-snapshot`）。
- 只在当前页/缓冲区是 `.md` / `.markdown` / `.eikon` 或 tree document 时装配：
  - `Document: <name> [source|document] rev <n> [unsaved]`
  - `Selection: (index:offset)-(index:offset)`
  - `Caret block: <kind> — "<text>"`（正文压成一行、80 字符截断）
- 其它 buffer（`.lisp` 等）返回空串，不增加 token；总长 600 字符；按 (agent, turn)
  缓存；`:selection` / `:node-at-point` 各 1s 超时。
- 探针 `dev/probes/check-document-context.lisp` 10/0（纯格式化）。live 验证补在
  `check-document-context-live.lisp`（9/0）：离屏 frame 打开 `.eikon`，真 bridge 下
  `editor-current-page` / `:selection` / `:node-at-point` 返回 page/revision/选区/
  光标块；`:selection` 用真实 SDL `C-space right right` 设出来。tree 页原先没有
  revision，已给 `editor-page-description` 补 `:revision`。
- 还没做的 P0 部分：`editor {op:"read-file"}` 优先、产品模式 turn prompt 去掉
  `pwd`/git status/pins（后者需要先有独立的 product mode，见 P1）。
