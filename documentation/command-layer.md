# 命令层：用户命令、内部命令与公共函数

> 状态：current；最后核对：2026-12-15（NY1：M-x 参数走 prompt-session、open-anything；复核 `:agent-callable` 计数；SM1：smex 并入 core；补 LR17 `lisp-indent-line`、2026-11-29 字号写回后的命令对照）。核心迁移完成（`DEFINE-COMMAND` 默认
> `:internal`、核心 legacy 清零）；其余包按同一约定迁移。
> 相关实现：[command-source.lisp](../code/gui/clim-esa/base/command-source.lisp)、
> [smex.lisp](../code/smex/smex.lisp)、[help.lisp](../code/gui/clim-esa/help.lisp)。

## 0. 一句话

`com-` 是 CLIM 命令的内部命名，不是用户 API。用户入口应当是无前缀的用户命令；
真正的实现逻辑放在普通函数里。

```text
键 / M-x / 帮助 / 包
        ↓
   用户命令（无 com-）
        ↓
   公共函数（普通 Lisp，不读当前 frame）
        ↓
   document / base

内部入口（timer / 后台线程 / 输入管线）
        ↓
   com-* 内部命令
        ↓
   公共函数
```

## 1. 三种可见性

| 可见性 | 标记 | 出现在 M-x / 用户帮助 | 用户键绑定 |
| :--- | :--- | :--- | :--- |
| `:user` | `DEFINE-USER-COMMAND` | 是 | 是，`BIND-USER-KEY` |
| `:internal` | `DEFINE-INTERNAL-COMMAND` | 否 | 否；内部代码用 `BIND-KEY` |
| `:legacy` | 历史迁移值 | 仅显式登记时 | 否 |

`:legacy` 只是历史兼容，不是长期层；`DEFINE-COMMAND` 现在默认 `:internal`，
所以除显式 `DEFINE-USER-COMMAND` 外，没有任何命令会因为“忘了迁”而漏进 M-x。
启动末尾的 `FINALIZE-CORE-COMMAND-VISIBILITY` 再做一次兜底。包在加载期定义的用户命令仍按包
自己的迁移进度处理。

## 2. 定义用户命令

```lisp
(eikonal.editor.base:define-user-command
    (find-file :name "Find file" :command-table global-table) ()
  "用户入口：问一条路径并打开文件（C-x C-f）。"
  (com-find-file))
```

纯转发的用户命令可以写 `:from`，省略 body：

```lisp
(define-user-command (describe-function :name "Describe function"
                     :command-table global-table
                     :from com-describe-function) ()
  "用户入口：描述一个函数或命令（C-h f）。")
```

`:from` 只支持无参数命令；宏展开成对内部命令的调用，第三个位置仍是 docstring。

规则：

- 命令符号不能带 `COM-`；宏在展开期就会拒绝；
- 用户命令只负责读当前上下文/交互参数，实现放在普通函数里；纯转发用 `:from`，
  不要重抄一遍 `(com-...)` body；
- `:name` 是 M-x 菜单/帮助显示名；M-x 的函数名是符号名（`find-file`）；
- 新用户键绑定用 `BIND-USER-KEY`，它会拒绝 `:internal`/`:legacy` 命令；
- 用户命令名不能撞 Common Lisp 已有符号（`apropos`、`delete-package` 已经撞过：
  现在分别叫 `apropos-symbols`、`delete-installed-package`，显示名仍是 `Apropos` /
  `Delete package`）。

## 3. 定义内部命令

```lisp
(eikonal.editor.base:define-internal-command
    (com-chat-refresh :name "Refresh chat" :command-table internal-table) ()
  ...)
```

内部命令：

- 不进 M-x、不进用户帮助列表；
- 不能通过 `BIND-USER-KEY` 绑；
- 可以由用户命令、timer、后台线程或输入管线调用；
- 仍然可以用 `BIND-KEY` 做内部绑定。

## 4. 已迁移的样板

| 用户命令 | 原内部命令 | 按键 |
| :--- | :--- | :--- |
| `find-file` | `com-find-file` | `C-x C-f` |
| `undo` | `com-undo` | `C-_`/`C-/`/`C-x u` |
| `redo` | `com-redo` | `C-?` |
| `describe-function` | `com-describe-function` | `C-h f` |
| `describe-variable` … `view-lossage` | `com-describe-variable` … | `C-h v/o/k/c/w/b/m/a/l` |
| `help-for-help` | `com-help-for-help` | `C-h ?` / `C-h C-h` |
| `list-packages` … `delete-installed-package` … `set-package-auto-load-mode` | `com-list-packages` … | M-x |
| `list-themes` … `describe-theme` | `com-list-themes` … | M-x |
| `isearch-forward` / `isearch-backward` | `com-isearch-*` | `C-s` / `C-r` |
| `query-replace` / `query-replace-regexp` | `com-query-replace*` | `M-r` / `M-q` |
| `open-object` / `revert-buffer` / `write-file` | `com-open-object` … | `C-M-o` / `C-x C-r` / `C-x C-w` |
| `toggle-editor` / `toggle-read-only` / `toggle-chat-panel` | `com-toggle-*` | `C-x e` / `C-x C-q` / `ESC` |
| `return-main-surface` / `toggle-main-document-surface` / `main-line-view-resume-editing` | `com-return-main-surface` / `com-toggle-main-document-surface` / `com-main-line-view-resume-editing` | `C-c C-r` / `C-x C-v` / `ESC`（line view 回 surface；surface 里 `ESC` 是 `toggle-chat-panel`） |
| `set-font-size` | `com-set-font-size` | `C-+` / `C--` / `C-0` |
| `show-noted-errors` / `reset-noted-errors` | `show-noted-errors` / `reset-noted-errors` | M-x |
| `save-font-size` | `save-font-size` | M-x |

字号命令作用于当前窗口，并把绝对值同步给新造的 document surface：

- `C-+` / `C--` 在当前字号上 ±1；
- `C-0` 回到初始字号；
- 初始字号默认由 UI scale 算出，可用 `EIKONAL_FONT_SIZE=8..200` 覆盖；
- 非法 `EIKONAL_FONT_SIZE` 回落 UI scale 默认。

`show-noted-errors` 显示被 `WITH-NOTED-ERRORS` 吞掉的错误：处数、总次数、前三个位置，
以及最近一次的具体 message、condition class 和位置；`reset-noted-errors` 清空去重表。

初始字号也可以在 `~/.eikonal.d/config.lisp` 里设：

```lisp
(eikonal.editor.base:set-initial-font-size 20)
```

它同时更新基础字号与默认 text style，等价于启动时设 `EIKONAL_FONT_SIZE=20`。
运行时调好字号后，`M-x save-font-size` 会把当前字号追加进同一份初始化文件。

正文字体族与聊天字体族也能在同一份 config 里分开换（fontconfig 族名；族里没有汉字
时中文仍走逐字回退）：

```lisp
;; 正文：族与 metrics 一起进外观设置；比例族（Noto Serif / Sans 这类）要 :metrics，
;; 否则 install-font-profiles 会按等宽档排（0.32 行距、不套阅读版心）。
(eikonal.editor.base:set-body-font-family "Noto Sans CJK SC" :metrics :proportional)
;; 聊天正文；比例族同样要同时给 :metrics。
(eikonal.editor.base:set-chat-font-family "Noto Sans CJK SC" :metrics :proportional)
;; 聊天里代码块/行内代码单独一族；底栏信息条与迷你缓冲也跟它。
(eikonal.editor.base:set-chat-code-font-family "JetBrains Mono")
```

三个函数也可以在运行中调用：它们会跑同一条 `apply-font-state`，已打开窗口的
编辑区/聊天/底栏/迷你缓冲立即换族（不重启）。`NIL` 回到默认（正文 Noto Sans Mono
CJK SC，聊天跟随正文，代码 run 跟聊天族）。`define-font-profile` 可以注册自己的 profile（如
`(define-font-profile :prose :match "Source Serif 4")`），`M-x set-font-profile`
给当前分区选一套；空串回到继承（视图 → buffer-local `:font-profile` → mode → 窗格
角色）。

| `save-buffer` | `com-save-buffer` / `com-document-editor-save` | `C-x C-s`（M-x 省略 `:buffer` 时按主编辑区 session 分派；普通函数改名为 `save-buffer-file`） |
| `execute-extended-command` | `com-execute-extended-command` | `M-x` |
| `chat-transcript-buffer` / `new-chat` / `chat-interrupt` … | `com-chat-*` | `C-c C-t` / `C-x n` / `C-c C-c` |
| `list-chats` | `com-list-chats` | `C-x l`（临时窗口：整页、`q`/`Esc` 关闭即销毁） |
| `comment-line` / `uncomment-line` | `com-comment-line` / `com-uncomment-line` | `M-;` / `C-M-;`（`TAB` 不绑缩进） |
| `lisp-indent-line` | —（新用户命令，调 `MODE-INDENT-LINE`） | M-x；只对 lisp-mode，`TAB`/`RET` 未接 |
| `complete-at-point` / `help-follow-link-at` / `set-mode` | `com-complete-at-point` … | `C-M-i` / mouse / M-x |
| `list-kill-ring` / `refresh-read-only` / `show-document-window` | `com-list-kill-ring` … | `C-c C-y` / M-x / `C-c v` |
| `chat-copy-markdown` / `chat-transcript-follow` / `chat-write` … | `com-chat-*` | `C-c C-m` / `C-c C-f` / `C-M-r` … |
| `goal` / `goal-status` / `goal-pause` / `goal-resume` / `goal-clear` / `plan-mode` / `todos` | —（新用户命令） | `C-c a g/s/p/r/c/m/t` |
| `markdown-preview` / `normalize-markdown-buffer` / `markdown-toggle-task-at-point` | `com-markdown-*` | 模式键 / M-x |
| `edit-image-alt-at-point` / `edit-image-alt` / `reload-image` | `com-edit-image-*` … | `C-c C-i` / `C-c C-d` |
| `edit-rich-text-at-point` | `com-edit-rich-text-at-point` | `C-c C-r`（`edit-rich-text-attributes` 没有键绑定） |
| `formula-structure-*` / `edit-formula-*` | `com-formula-structure-*` … | `C-c C-e` 一族 / `C-c C-m` |
| `insert-formula` / `formula-next-empty-slot` / `formula-exit` / `formula-complete-symbol` | 包命令（`eikonal.math`） | `.eikon` `C-c C-m` / `Tab` / `C-c C-]` / `C-c C-\` |
| `formula-mark-subexpression` / `formula-select-parent` / `formula-add-selection` / `formula-copy-subexpression` / `formula-cut-subexpression` / `formula-paste-subexpression` | 包命令（`eikonal.math`） | `C-c C-@` / `C-c C-A` / `C-c C-+` / `C-c C-a` / `C-c C-x` / `C-c C-v` |
| `formula-insert-template` / `formula-choose-template` / `formula-insert-symbol` / `formula-choose-symbol` | 包命令（`eikonal.math`） | `C-c C-;` / `C-c C-}` / `C-c C-'` / `C-c C-|` |

`save-buffer` / `write-file` 的 M-x 入口都按**当前页面**分派：省略 `:buffer` 时问主
编辑区的 session，`.md` / `.eikon` 的 tree document 与普通缓冲区走同一条；显式给
`:buffer` 的脚本/agent 调用仍只作用于那块缓冲区。`toggle-read-only` 没有参数，总是
作用于当前页面。`C-x C-q` 同时翻
session 与 tree document / buffer 的只读标志，避免「buffer 已可写、session 还只读」。

这些命令的 M-x 名字、C-h 显示名、按键都已经指向用户命令；旧 `com-*` 仍在镜像里，
但已标为 `:internal`，用户入口不再列出。

## 5. 当前边界

- M-x 候选过滤：`COMMAND-LINE-ENTRIES-OF-TABLE` 只保留 `COMMAND-VISIBLE-P`；
- C-h f/w/b/a 的候选/按键表过滤内部命令；
- `FIND-COMMAND-BY-NAME` 不把内部命令当成用户名字解析；
- `BIND-USER-KEY` 拒绝非 `:user` 命令；
- `DEFINE-USER-COMMAND` 拒绝 `COM-` 前缀；
- 审计：旧 `check-command-layer` 与 `check-command-recovery` 都已随 2026-11-23 审计收缩
  退役；命令可见性/元数据由 `check-api-surface` 与 `eikonal.editor.api` 的导出面覆盖。

### 5.1 M-x 参数选择与 open-anything（NY1，2026-12-15）

- M-x 选完命令后，如果所有必填参数都有补全候选（`mode` / `minor-mode` /`(member ...)` /
  `(or ...)` / `(completion ...)`），参数改用 `prompt-session` 的 chooser card 逐个选择；
  选完仍在同一条 `execute-frame-command` 路径执行。多参数逐卡推进，Esc 取消不执行。
- 有自由文本 / 节点 / 整数等无候选参数的命令，仍走 `READ-COMMAND-ARGUMENTS` 原来的逐个
  读取与回落；键绑定、Lisp、agent 的显式参数不弹。
- `M-x open-anything`：一个 prompt 挂 files / buffers / commands / symbols / chats 五个
  source；Enter 跑当前 source 的默认 action，Tab 在当前 source 的多个 action 间循环。
- prompt/session 模型在 [prompt.lisp](../code/gui/clim-esa/prompt.lisp)，chooser 适配在
  [chooser-pane.lisp](../code/gui/clim-esa/chooser-pane.lisp)，多 source 入口在
  [open-anything.lisp](../code/gui/clim-esa/open-anything.lisp)。这些符号目前导出在
  `eikonal.editor.base`，还没进 `eikonal.editor.api`；等有真实包消费者再收进共享面。

## 6. 命令元数据（安全级 / 审批 / 撤销组 / agent 可调用）

命令的**执行策略**只有一份来源：命令层登记的元数据表。`DEFINE-USER-COMMAND`
（以及 `DEFINE-INTERNAL-COMMAND` / `DEFINE-COMMAND`）的 name-and-options 里可以写：

```lisp
(define-user-command (comment-line :name "Comment line" :command-table global-table
                                  :safety :write :approval :never
                                  :undo-group t :agent-callable :yes)
    (&key (buffer 'buffer :default (current-buffer)))
  ...)
```

| 键 | 取值 | 缺省 |
| :--- | :--- | :--- |
| `:safety` | `:read` / `:write` / `:destructive` | `:write` |
| `:approval` | `:never` / `:ask` | `:ask` |
| `:undo-group` | `t` / `nil` | `nil` |
| `:agent-callable` | `:yes` / `:no` / `:conditional` | `:no` |
| `:condition` | 字符串，`:conditional` 的前置条件说明 | `nil` |
| `:condition-predicate` | `(lambda (frame) ...)` 或函数符号 | 「缓冲区必须已有文件」 |

规则：

- 这些键在宏展开时被摘掉，不传给 CLIM；其余 `:name` / `:command-table` 照旧。
- **缺省 fail-closed**：没登记的命令 `platform-command-policy` 给
  `:callable :no`、`:approval :ask`、`:safety :write`，并标 `:declared nil`。
- 内部命令永远 `:callable :no`，即使误登记 `:agent-callable :yes`。
- `platform-command-plist` / `platform-commands` / `platform-command` 直接读这份
  元数据（`C-h` 的显示名/按键/来源仍走 `help-data`），`platform.lisp` 不再保留
  业务白名单表。
- 直接用 `eikonal.clim:define-command` 定义命令的包，用
  `eikonal.editor.base:register-command-metadata` 登记同样的字段；非法值加载期报错。
- `PLATFORM-CALL-COMMAND` 执行前检查 `:agent-callable` 与 `:condition`，拒绝时
  报 `COMMAND_NOT_AGENT_CALLABLE` / `COMMAND_ARGS_UNSUPPORTED`，不会「先跑再说」。

包作者用法见 [extending.md](extending.md)。原 `check-command-contract` 已随 2026-11-23
门禁收缩退役；当前没有独立的命令元数据审计，改声明后跑 `make test`，再在活窗口手工验
fail-closed、M-x 与运行时同一条 `execute-frame-command` 路径、撤销组。

### 6.1 命令结果（Cut 2）

命令边界（`gui-commands.lisp` 的 `execute-frame-command :around`）现在同时产出
`COMMAND-OUTCOME`：撤销分组、document 事务、`after-command-hook` 仍在同一处，
结果是多出来的一份数据，不是第二条执行路径。

```lisp
;; 成功
(:status :ok :command "comment-line" :args ... :value ...
 :code nil :message nil :recoveries nil :undo-group t)
;; 失败
(:status :failed :command "…" :code "COMMAND_FAILED"
 :message "…" :recoveries ((:name :retry :label "…")))
```

- 键盘 / M-x / 脚本没有外部结果对象，最近一条结果落在 frame 的
  `FRAME-LAST-COMMAND-OUTCOME`（帧交接命令不覆盖它）；
- agent 走 `EXECUTE-COMMAND`，拿到同一个 `COMMAND-OUTCOME` 对象；命令体失败不抛
  字符串，`PLATFORM-CALL-COMMAND` 抛 `COMMAND-FAILED`，条件里带完整 outcome；
- `:recoveries` 只收**关键字命名**的 restart（本项目的约定），CLIM 自己的
  `ABORT` / `CONTINUE` 不算业务恢复项；
- 恢复：人机交互时 `*COMMAND-RESTART-CHOOSER*` 在迷你缓冲里列恢复项、选中即
  `invoke-restart`（真实窗口在 `run.lisp` 设成 `:prompt`）；agent 用
  `PLATFORM-CALL-COMMAND … :recovery NAME` 重调，失败点上调同一个 restart；
- 已挂 restart（5 条）：只读 `:allow-once`、保存冲突 `:overwrite` / `:save-as` /
  `:cancel`、坏页面 `:open-source`、包加载失败 `:skip`、损坏快照 `:discard`；
- 原审计：`dev/audits/check-command-recovery.lisp`（17 项；与 `check-command-outcome` /
  `check-restarts` 一样已随 2026-11-23 门禁收缩退役；当前没有独立自动审计）。

## 7. 还没做

- 核心 legacy 已清零；Markdown / image / rich-text / math 包的命令也已迁到用户层；
- 其余包仍要按同一约定（`define-user-command` / `define-internal-command`）迁移；
- 41 个用户命令声明了 agent 可调用的元数据（39 个 `:yes` + 2 个 `:conditional`；2026-12-04 扫描。原 `check-command-contract` 固定断言 14 条，审计已退役）；
  其余用户命令保持 fail-closed，
  要放开就在命令定义处加声明（不是改核心表）；
- `DEFINE-MODE :keys` 还没有强制用户命令校验；
- `eikonal.api` 已导出 `define-user-command` / `bind-user-key` / `user-command-p`；
  `register-command-metadata` / `command-metadata` 仍在 `eikonal.editor.base`，没有进 api；
- `USER-COMMAND-P` 只是可见性/契约，不是 Lisp 访问控制；用户仍可以用 `::` 调内部符号。
