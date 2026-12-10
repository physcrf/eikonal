# PA1 Lisp AI 写入的 paredit 平衡闸门

> 状态：**completed（2026-12-10）**。PA1.0–PA1.5 已完成；PA1.6 记录为边界决定
> （不扩展到 harness `fs`/`bash`），PA1.7（模式行/交互 paredit）按用户要求暂缓。
>
> 目标：AI 通过 eikonal 写 Lisp 时，**一次批量编辑事务结束后括号必须平衡**；
> `paredit-mode` 是这个策略的载体，不平衡就整批回滚。
>
> 非目标（本任务不做）：smartparens；交互式 paredit（电动括号、`slurp`/`barf`、
> 结构导航）；强制人类输入；模式行隐藏；把 `.lisp` 的所有外部写入统一收进 eikonal。

## 0. 为什么做这个

AI 的写入不经过键盘命令表：

- `editor-act {op:"edit"}` 走 `EDITOR-APPLY-EDIT`，直接按 document 位置改文本；
- `lisp-source {op:"replace-form"}` 与 `{op:"write-file"}` 也汇到同一条
  `EDITOR-APPLY-EDIT`；
- 模式只影响按键，不会自动约束 tool 写入。

因此“让 AI 打开 paredit-mode”本身不是约束；真正要保证的是：**AI 的写入事务
在提交前过一次结构校验**。否则一次漏写 `)` 会留下一个语法坏掉的源码文件，
后续编译/加载才报错，AI 和人都要多花一轮定位。

## 1. 唯一不变量

对 Lisp 缓冲区（`lisp-mode`）的每次 AI 批量编辑：

1. 全部 op 应用完之后、事务提交之前，扫描最终纯文本；
2. 括号必须成对，且字符串、`;` 行注释、嵌套 `#|...|#` 块注释、字符字面量
   不参与括号计数；
3. 不满足就报 `PAREDIT_UNBALANCED`，整批回滚，revision 不变，不留撤销条目；
4. 合法的多 op 批量编辑允许中途暂时不平衡，只看最终文本。

这条不变量**不是**完整 paredit：不检查 form 是否可读、缩进、reader macro 合法，
只检查括号/字符串/块注释的结构完整性。

## 2. 当前状态（PA1.0 已完成）

| 部件 | 位置 | 状态 |
| :--- | :--- | :--- |
| 容错括号扫描 | [code/lisp-mode/structure.lisp](../../code/lisp-mode/structure.lisp) | 完成 |
| `paredit-mode` / 校验器 / 条件 | [code/lisp-mode/paredit.lisp](../../code/lisp-mode/paredit.lisp) | 完成 |
| AI 写入闸门 | [code/gui/clim-esa/editor-edit-apply.lisp](../../code/gui/clim-esa/editor-edit-apply.lisp) | 完成 |
| 工具描述 | [code/chat/harness/harness-tool-registration-buffers.lisp](../../code/chat/harness/harness-tool-registration-buffers.lisp) | 完成 |
| 系统/导出 | `eikonal.lisp-mode.asd`、`packages.lisp` | 完成 |

行为：

- 目标不是 Lisp 缓冲区时校验器直接返回；
- 是 Lisp 缓冲区时按需启用 `paredit-mode`，再扫描最终文本；
- 失败时 `PAREDIT_UNBALANCED` 在 `editor-apply-edit` 的事务内抛出，
  `:commit-on-error nil` 使整批回滚；
- 覆盖 `editor-act edit`、`lisp-source replace-form`、`lisp-source write-file`。

PA1.0 的实际验证见 §8「结果」。

## 3. 切片

### PA1.1 封 `call-command` 旁路（P0，未开工）

**问题**：AI 可以 `editor-act {op:"call-command"}` 调 `com-delete`、
`com-kill-line` 等直接写 document 的命令，绕过 `EDITOR-APPLY-EDIT`。
`com-delete` 一类命令甚至不走 `SESSION-EDIT`，只在 document 层删节点。

**方案 A（简单、推荐先做）**：

- Lisp 缓冲区上，AI 的 `call-command` 只允许非内容写命令（白名单，如
  `save-buffer`、`undo`、`redo`）；
- 其余命令返回明确错误，提示改用 `editor-act edit` / `lisp-source`。

**方案 B（完整、成本高）**：

- 在命令事务提交前跑同一个结构校验，让 `call-command` 的编辑也回滚；
- 需要确认 `execute-command` 的事务边界，以及直接 `doc:document-delete`
  的命令是否都包在同一个事务里；
- 如果命令不经过 `SESSION-EDIT`，还要给命令循环加一个“提交前校验”钩子。

**验收**：

- AI `call-command` 删除一个 `)` → 被拒，buffer 文本与 revision 不变；
- 非写命令（保存、undo）仍可用；
- 人类 `call-command` 不受影响（或按模式策略单独决定）。

**拥有文件**：`code/gui/clim-esa/editor-tools.lisp`（`editor-call-command-in-frame`）、
`code/gui/clim-esa/platform-command.lisp`、必要时 `code/base/document-session-edit.lisp`。

### PA1.2 扫描器补 Common Lisp 转义（P0，未开工）

当前扫描器只处理字符串、行注释、块注释、字符字面量，还缺：

- `|foo(bar|`：多字符转义符号，括号是符号字符，不是结构；
- `\(`、`\)`：字符串外的单字符转义，括号是符号字符。

需要补：

- `|...|` 跳过到闭合 `|`，内部 `\` 转义下一个字符；
- 字符串/注释外遇到 `\`，跳过下一个字符；
- `#|...|#` 的处理要在 `|...|` 之前/之后分清楚：`|#|` 是符号，不是注释；
- `#;`、`#+`、`#-` 的括号仍按源码计数（被跳过的 form 也必须可读）。

**验收**：`|(|`、`|)|`、`\(`、`\)`、`|a;b|`、`|a"b|`、`|a\|b|` 不参与括号计数；
`#|` 嵌套、`#\(`、`#\)` 仍正确。

**拥有文件**：`code/lisp-mode/structure.lisp`。

### PA1.3 可重复 check / probe（P1，未开工）

PA1.0 的验证是手工 scratch 脚本，已删除。需要留下可重复入口：

- 优先 `dev/checks/check-lisp-paredit.lisp`，或
- 只做 `dev/probes/check-paredit-ai.lisp`（不进 `make test` 的“4 条核心检查”）。

覆盖：

- 不平衡插入被拒、revision 不变、没有撤销条目；
- 平衡批量插入通过；
- 一个合法多 op 编辑中途不平衡、最终平衡 → 通过；
- `replace-form` / `write-file` 路径；
- 字符串、行注释、嵌套块注释、`#\(`、`#\)`、`|...|`、`\(`。

**决定点**：进 `make test` 会改变现在“4 条核心检查”的数字并需要同步文档；
只做 probe 则保持门禁口径。按本仓“不要门禁”的口径，默认只做 probe，除非要把它
当成长期回归。

**拥有文件**：`dev/checks/check-lisp-paredit.lisp` 或
`dev/probes/check-paredit-ai.lisp`；若进 `make test`，再加
`code/test/checks.lisp`。

### PA1.4 错误契约与诊断（P2，未开工）

- `PAREDIT_UNBALANCED` 目前是 `eikonal.lisp-mode` 自己的条件，AI 能读到消息，
  但没有 `DOCUMENT_CHANGED` 那样的稳定 `code` 字段；
- 可以给条件加 `code` reader，或让 `editor-edit` 的错误契约登记
  `PAREDIT_UNBALANCED`；
- `editor-mode` / `lisp-state` 暴露 `paredit-mode` 状态与 `last-report`；
- `lisp-source replace-form` / `write-file` 的工具描述也补一句平衡检查；
- 缓冲区在 AI 编辑前已经不平衡时，错误里区分“编辑前已有 N 个未闭合”和
  “本次编辑新增的不平衡”；策略上仍要求最终平衡，AI 必须一次批量修好。

**拥有文件**：`code/lisp-mode/paredit.lisp`、`code/gui/clim-esa/editor-edit-apply.lisp`、
`code/chat/harness/harness-tool-registration-buffers.lisp`、
`code/chat/harness/harness-tool-registration-inspect.lisp`（若补 `editor-mode` 输出）。

### PA1.5 文档与仓库收尾（P2，未开工）

- `CHANGELOG.md` 的“未发布”加一条 PA1 条目；
- `documentation/status.md` 的宿主 Lisp 模式行补 `paredit-mode` 的 AI 平衡约束；
- 改了 `.asd` components，按需跑 `make index`；
- 本任务完成后更新 §8、从 §1 队列移除并归档；
- 当前 `CHANGELOG.md` 有另一个窗口的改动，追加时只加自己的条目，不碰别人的。

**拥有文件**：`CHANGELOG.md`、`documentation/status.md`、
`documentation/tasks/README.md`、本文件；按需 `documentation/project-index.sexp`。

### PA1.6 `fs` / `bash` 边界决策（P3，未开工）

如果要求“AI 用任何工具都不能写不平衡的 Lisp”，只靠 eikonal 做不到：

- harness 的 `write` / `bash` 直接写文件，不经过 `EDITOR-APPLY-EDIT`；
- `bash` 还能绕过任何后缀策略；
- 要封死需要 harness 文件策略或 OS 沙箱路径规则，属于另一个窗口/任务。

本任务默认只承诺：**通过 eikonal 编辑器写入的 Lisp**。是否扩展到文件级，需要单独
决定，不在 PA1.0–PA1.5 的范围内。

**拥有文件**：待定；若做 harness 侧，另开任务。

### PA1.7 模式行与交互式 paredit（P3，暂缓）

- 模式行隐藏需要给 mode 加 `:mode-line` 开关（当前 `paredit-mode` 会显示 `Par`）；
- 电动括号、`slurp`/`barf`、结构导航是 paredit 的交互面，当前完全没做；
- 用户已明确“先只考虑 AI 写 Lisp”，这两项留到 PA1 之后。

## 4. 验收场景

**活窗口**（人工）：

1. 开 `./run.sh`，打开一个 `.lisp` 文件；
2. 用 AI `editor-act edit` 插入一个 `(`（不带 `)`）→ 报 `PAREDIT_UNBALANCED`，
   buffer 文本与 revision 不变，undo 没有新条目；
3. 一次批量插入 `(foo)` → 成功，一条撤销；
4. 用 AI `lisp-source replace-form` 写入不平衡的新 form → 被拒；
5. 用 AI `lisp-source write-file` 写整文件，含未闭合字符串/块注释 → 被拒；
6. 在字符串、注释、`#\(`、`#\)`、`|...|`、`\(` 上各试一次，确认不误判；
7. 大文件（≥ 5k 行）上编辑一次，记录扫描延迟。

**按需探针**：

- 扫描器纯函数用例（PA1.3）；
- 直接调用 `EDITOR-APPLY-EDIT`：不平衡回滚、平衡通过；
- 若 PA1.1 做方案 B，加一个 `call-command` 删除 `)` 的回归。

## 5. 风险与回退

| 风险 | 处理 |
| :--- | :--- |
| 扫描器误判竖线转义 / `\(` | PA1.2 先补转义，再扩大用例 |
| 全量扫描拖慢大文件 | 先测；必要时按 revision 缓存或增量扫描 |
| 编辑前已不平衡，AI 无法小改 | PA1.4 区分“编辑前已有”和“本次新增”；仍要求最终平衡 |
| `call-command` 方案 B 牵扯命令事务边界 | 先做方案 A 白名单；方案 B 另开切片 |
| 与另一个窗口同时改 `CHANGELOG.md` | 只追加自己的条目，不 `git add -A` |
| 回退 | PA1.0 已独立提交 `e0fd5089`；后续切片各自提交，出问题单切片 `git revert` |

## 6. 非目标

- 不做 smartparens；
- 不做人类输入的电动括号/结构命令；
- 不把 `.lisp` 的外部 `fs`/`bash` 写入收进 eikonal（除非 PA1.6 单独决定）；
- 不把模式行隐藏塞进 PA1（另开 mode 任务）；
- 不追求“编辑过程中永远平衡”，只要求事务结束时平衡。

## 7. 规划状态

| 切片 | 状态 | 备注 |
| :--- | :--- | :--- |
| PA1.0 扫描器 + paredit-mode + AI 闸门 | 完成（2026-12-10，`e0fd5089`） | 覆盖 `edit` / `replace-form` / `write-file` |
| PA1.1 封 `call-command` 旁路 | 完成（2026-12-10） | 白名单 save/write/undo/redo；其余报 `PAREDIT_COMMAND_BLOCKED` |
| PA1.2 扫描器补竖线/反斜杠转义 | 完成（2026-12-10） | `|...|` + `\`；未闭合竖线符号单列条件 |
| PA1.3 可重复 check/probe | 完成（2026-12-10） | `dev/probes/check-paredit-ai.lisp` 38/0 |
| PA1.4 错误契约/诊断 | 完成（2026-12-10） | 稳定 `code`、编辑前报告、`:paredit` 状态 |
| PA1.5 文档/CHANGELOG/归档 | 完成（2026-12-10） | CHANGELOG / status / 任务文件 |
| PA1.6 `fs`/`bash` 边界 | 边界决定（2026-12-10） | 不扩展到 harness 文件写入；需要时另开任务 |
| PA1.7 模式行/交互 paredit | 暂缓 | 用户明确先只做 AI 写入 |

## 8. 结果

### PA1.0（2026-12-10）

改了：

- 新增 `code/lisp-mode/structure.lisp`：容错括号扫描；
- 新增 `code/lisp-mode/paredit.lisp`：`paredit-mode`、`paredit-unbalanced`、
  `validate-lisp-edit-for-tool`；
- `code/lisp-mode/eikonal.lisp-mode.asd`、`code/lisp-mode/packages.lisp`：加入文件/导出；
- `code/gui/clim-esa/editor-edit-apply.lisp`：事务内、全部 op 应用后校验；
- `code/chat/harness/harness-tool-registration-buffers.lisp`：`editor-act edit`
  描述补 `PAREDIT_UNBALANCED`。

跑过：

- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`，`0 own compile`；
- `make test`：383 项，0 失败；
- 直接调用 `EDITOR-APPLY-EDIT`：
  - 插入单个 `(` → `PAREDIT_UNBALANCED`，文本仍是 `(defun foo ())`，revision 0；
  - 插入平衡的 `(bar)` → 成功，revision 1；
- 扫描器手工用例：平衡、未闭合、多余 `)`、字符串、行注释、嵌套块注释、
  `#\(`/`#\)`、未结束字符串/块注释。

未做：

- 没开真实窗口验收；
- 没做模式行隐藏（会显示 `Par`）；
- 没封 `call-command`、`fs`/`bash`；
- 没补 `|...|` / `\(` 转义；
- 没留可重复 check/probe。

提交：`e0fd5089`（只含 PA1.0 的 6 个文件；工作树里其他窗口的
`CHANGELOG.md` / `typesetting` 改动未带入）。

### PA1.1–PA1.5（2026-12-10）

改了：

- `code/lisp-mode/structure.lisp`：`%paredit-skip-escaped-symbol`；字符串外的 `\` 跳过
  下一个字符；新增 `:unterminated-escaped-symbol`；扫描器用例覆盖 `|(|`、`|)|`、
  `|a;b|`、`|a"b|`、`|a\|b|`、`\(`、`\)`。
- `code/lisp-mode/paredit.lisp`：条件加稳定 `code` 与 `before-report`；校验器接受
  `:before-text`；新增 `paredit-status`（active + last-report 摘要）。
- `code/gui/clim-esa/editor-edit-apply.lisp`：编辑前抓 Lisp 缓冲区文本，传给校验器。
- `code/gui/clim-esa/platform-command.lisp`：Lisp 缓冲区上 `call-command` 白名单
  `save-buffer` / `write-file` / `undo` / `redo`，其余执行前报
  `PAREDIT_COMMAND_BLOCKED`。
- `code/gui/clim-esa/platform.lisp`、`platform-runtime.lisp`、
  `code/chat/harness/harness-platform-query.lisp`：`editor-mode` / `lisp-state` 的
  `:buffer` 带 `:paredit`，文本输出多一行。
- `code/chat/harness/harness-devtools.lisp`：`lisp-source` 描述写明平衡闸门。
- `dev/probes/check-paredit-ai.lisp`（新）：38 项。

跑过：

- `dev/probes/check-paredit-ai.lisp`：38 检查，0 失败；
  - 不平衡插入被拒，正文、revision、撤销深度都不变；
  - 平衡批量与「多 op 中途不平衡、最终平衡」通过；
  - 白名单放行 save/write/undo/redo，拒绝 com-delete / com-kill-line / com-delete-word。
- `make test`：383/0；`make test-fast`：417/0。
- 扫描器已用本仓 `lisp-delimiter-scan` 扫过本轮改动的全部 `.lisp` 文件（0 未闭合）。

未做：

- 没开真实窗口验收（PA1.4 的 `editor-mode` 文本输出只在纯层探针外验证到 plist）；
- PA1.6 不扩展 harness `fs`/`bash`；PA1.7 交互 paredit 仍暂缓。
