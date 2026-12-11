# EA1 editor-act 的副作用：破坏性命令先 checkpoint，input 的 settle 与 restore 要可解释

状态：**完成**（2026-12-11）；拥有文件：`code/chat/harness/harness-platform-query.lisp`（`%EDITOR-COMMAND-GATE`）、
`code/chat/harness/harness-devtools.lisp`（注册/接线）、`code/gui/clim-esa/platform-command.lisp`、
`code/gui/clim-esa/platform-ui.lisp`、`code/chat/harness/harness-tool-registration-platform.lisp`、
`dev/probes/check-editor-act-effects.lisp`（新建）。**不恢复逐次审批；把「可逆」做成机制。**

## 0. 为什么现在做

- 编辑器工具族已全免审批（`6ce5b0ee`），含 `editor-act {op:"call-command"}`；`revert-buffer`
  这类会丢未保存改动的命令不再逐次问。免审批是用户决定，但 `no-gates.md` §4 承诺的
  「回合前 checkpoint」没有对应实现：`lisp-checkpoint` 只覆盖源码/包，不覆盖缓冲区。
- `%wait-ui-quiet`（`platform-ui.lisp:476`）以「两次快照相等」为静默判据，40ms 一拍，
  推完事件第一拍就可能相等 → 过早返回 `moved:no`。
- `restore`（`platform-ui.lisp:607` 附近）只恢复 caret/滚动/焦点，不恢复文本：探测时打进
  composer 的字会留在用户输入框里。

## 1. 目标

1. 会丢未保存改动的编辑器命令，执行前自动 checkpoint；checkpoint 失败则命令不执行。
2. `input` 的 settle 以「目标状态不再变化」为准，而不是「两次采样相等」。
3. `restore` 要么把探测造成的文本改动恢复，要么明确返回 `:left-text`。

## 2. 切片

### S1 破坏性命令的 checkpoint

- 命令元数据加 `:discards-unsaved`（或沿用现有 `:agent-callable` 表加一列）；先标
  `revert-buffer`、`kill-buffer`（有未保存时）、`revert-all` 这类。
- `%EDITOR-COMMAND-GATE`（`harness-platform-query.lisp:184`）命中时：先做 buffer checkpoint（把 buffer 文本 + revision +
  caret 写进状态目录，0600），成功才放行；返回结果带 `:checkpoint` id。
  实现可以复用 `eval-agent.lisp` 的 checkpoint 目录与命名，不要另造一套。
- checkpoint 失败（磁盘满/权限）时拒绝命令，而不是「先删了再说」。

**验收**：未保存缓冲区执行 `revert-buffer` → 结果有 checkpoint id，`M-x undo` 或
从 checkpoint 恢复能拿回原文（恢复入口可与 `lisp-checkpoint` 共用，不要求新命令名）；
把状态目录设为只读 → 命令被拒且缓冲区未变。

### S2 settle 改成「状态稳定」

- 签名用 `revision + caret(index,offset) + scroll + focus`（必要时加 pane 宽度），
  连续 **≥2 帧**相同、且至少经过 2 个事件循环轮次才返回；`settle-ms` 是最小间隔，不是
  「采样两次就够」。
- 返回 `:settled-ms` 与 `:polls`，让调用方知道等了多久；超时仍返回最后状态并标
  `:settled nil`。
- `moved` 用同一签名比较 before/after，避免「记录数变了但 caret 没动」被当成 moved。

**验收**：构造一个「第二帧才重绘」的 case（延迟 60ms 的 timer 重绘），旧实现返回
`moved:no`，新实现等到第二帧；正常按键的 `elapsed-ms` 不明显变长（±20ms）。

### S3 restore 的剩余物

- `:text` 型 input：restore 时从 checkpoint 恢复缓冲区文本（若目标 buffer 在探测中
  被改过且是本次会话的探测写入），或至少返回 `:left-text {:pane ... :before ... :after ...}`。
- 键输入造成的文档改动同理：能恢复就恢复，不能就在结果里列出，不静默。

**验收**：往 composer 打 `abc` 再 `restore:true` → composer 为空，或结果含 `:left-text`
且能看出是 `abc`；往未保存 buffer 打字符再 restore → revision/正文回到 before。

## 3. 约束

- 不恢复逐次审批；不新增用户可见的确认框。审批面是用户决定，这条只补可逆性。
- checkpoint 只写状态目录/`.git` 下，不进版本库；格式与现有 `lisp-checkpoint` 对齐。
- `restore` 失败不能 throw；记录在结果里，让父代理决定。
- 与 SD1 的锁/HEAD 提示无关，不要混进同一条提交。

## 4. 新会话 brief

先读 `%EDITOR-COMMAND-GATE`（`platform-command.lisp`）、`%wait-ui-quiet` / `platform-input`
（`platform-ui.lisp:476` 起）、现有 checkpoint 目录（`eval-agent.lisp:559` 起）。
先写探针复现「revert 丢改动」和「settle 早退」，再改。开工前 acquire 锁。

## 5. 结果（2026-12-11，完成）

改了：

- `code/gui/clim-esa/base/command-source.lisp`：命令元数据新增 `:discards-unsaved`；
  `register-command-metadata` 收下并校验，`define-user-command` 的声明自动带过来。
- `code/gui/clim-esa/files.lisp`：`revert-buffer` 标 `:discards-unsaved t`；
  `+PAREDIT-AI-COMMAND-ALLOWLIST+` 放行 `revert-buffer`（它从盘上整份重读，不会留下
  半截括号；以前在 Lisp 缓冲区被 PAREDIT_COMMAND_BLOCKED 误伤）。
- `code/gui/clim-esa/platform.lisp`：`platform-command-policy` / `platform-command-plist`
  透出 `:discards-unsaved`。
- `code/gui/clim-esa/platform-command.lisp`：`%checkpoint-unsaved-document` 在
  破坏性命令执行前把缓冲区 **text + revision + caret + buffer/path/command** 写到
  `<state>/buffer-checkpoints/<id>.sexp`（0600，走
  `eikonal.file-io:call-with-atomic-output-file`）；写失败抛
  `CHECKPOINT_FAILED`，命令不执行；成功结果带 `:checkpoint` / `:checkpoint-path`。
- `code/gui/clim-esa/platform-ui.lisp`：`%wait-ui-quiet` 改成「连续
  `+ui-settle-stable-polls+`=2 次签名相同」才返回，并返回
  `(:state :settled :polls :elapsed-ms)`；`platform-input` 的结果带
  `:settled` / `:polls` / `:settled-ms`。restore 新增
  `%restore-input-state`：把 `:input` / `:editor` 的 buffer 正文换回 before-text；
  换不回去就在 `:left-text` 里给出 before/after，不静默。
- `dev/probes/check-editor-act-effects.lisp`（新建，手动探针）。

绿后数字（`@@@ EDITOR-ACT-EFFECTS-OK`，11 项 0 失败）：

- `revert-buffer` 结果 `:checkpoint "4005969381-560177"`，文件 0600，数据含
  `:revision 2 :caret (2 0)` 与 `EDITED` 前像；重读后正文回到盘上内容。
- 把 `buffer-checkpoints/` 设成 0500：命令被 `CHECKPOINT_FAILED` 拒绝，
  缓冲区仍是 `... AGAIN`（没被清掉）。
- 60ms 后才改状态的 case：`settled=T polls=4 elapsed=241ms`（旧实现第一拍就返回）。
- composer 打 `abc` 再 `restore:true`：`:text-restored T`，after 为空。

偏差/未做：

- checkpoint 只覆盖 `base:buffer`；`.md`/`.eikon` tree document 的未保存正文还没
  前像（树文档不是一条 buffer 字符串），在文件里明说。
- restore 只在 buffer 上替换正文；tree document / 只读 transcript 走
  `:left-text` 报告。
- 未开真实用户窗口；探针用离屏 frame + 真实 SDL 事件（L1）。
