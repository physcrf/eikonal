# 命令层：用户命令、内部命令与公共函数

> 状态：current；最后核对：2026-12-30。核心命令迁移完成（`DEFINE-COMMAND` 默认
> `:internal`）；其余包按同一约定迁移。相关实现：
> [command-source.lisp](../code/gui/clim-esa/base/command-source.lisp)、
> [smex.lisp](../code/smex/smex.lisp)、[help.lisp](../code/gui/clim-esa/help.lisp)。

## 0. 一句话

`com-` 是 CLIM 命令的内部命名，不是用户 API。用户入口是无前缀的用户命令；实现逻辑放
普通函数里。

```
键 / M-x / 帮助 / 包 → 用户命令（无 com-）→ 公共函数（普通 Lisp，不读当前 frame）
内部入口（timer / 后台线程 / 输入管线）→ com-* 内部命令 → 公共函数
```

| 可见性 | 标记 | 出现在 M-x / 用户帮助 | 用户键绑定 |
| :--- | :--- | :--- | :--- |
| `:user` | `DEFINE-USER-COMMAND` | 是 | 是，`BIND-USER-KEY` |
| `:internal` | `DEFINE-INTERNAL-COMMAND` | 否 | 否；内部代码用 `BIND-KEY` |

`DEFINE-COMMAND` 现在默认 `:internal`，所以除显式 `DEFINE-USER-COMMAND` 外，没有命令会
因为“忘了迁”漏进 M-x。

## 1. 定义命令

```lisp
(eikonal.editor.base:define-user-command
    (find-file :name "Find file" :command-table global-table) ()
  "用户入口：问一条路径并打开文件（C-x C-f）。"
  (com-find-file))
```

纯转发可写 `:from` 省略 body（只支持无参数命令）。规则：命令符号不能带 `COM-`（宏展开期
拒绝）；用户命令只负责读当前上下文/交互参数，实现放普通函数；`:name` 是 M-x/帮助显示名，
M-x 的函数名是符号名；新用户键绑定用 `BIND-USER-KEY`（只接受 `:user` 命令）；用户
命令名不能撞 Common Lisp 已有符号（`apropos`、`delete-package` 已经撞过，现名
`apropos-symbols`、`delete-installed-package`）。
内部命令用 `define-internal-command`，不进 M-x/用户帮助、不能 `BIND-USER-KEY` 绑，可由
用户命令、timer、后台线程或输入管线调用，仍可用 `BIND-KEY`。

## 2. 当前用户命令与键

| 用户命令 | 按键 |
| :--- | :--- |
| `find-file` / `save-buffer` / `write-file` | `C-x C-f` / `C-x C-s` / `C-x C-w` |
| `new-tab` / `close-tab` / `next-tab` / `previous-tab` | `C-M-N` / `C-M-W` / `C-TAB` / `C-S-TAB` |
| `switch-tab` / `list-tabs` | `C-x b` / `C-x C-b`（`M-x list-tabs` 同义） |
| `undo` / `redo` | `C-_`/`C-/`/`C-x u` / `C-?` |
| `describe-function` … `view-lossage` / `help-for-help` | `C-h` 家族（见 help-system.md） |
| `isearch-forward` / `isearch-backward` / `query-replace` / `query-replace-regexp` | `C-s` / `C-r` / `M-r` / `M-q` |
| `open-object` / `revert-buffer` | `C-M-o` / `C-x C-r` |
| `toggle-editor` / `toggle-read-only` / `toggle-chat-panel` | `C-x e` / `C-x C-q` / `ESC` |
| `return-main-surface` / `toggle-main-document-surface` / `main-line-view-resume-editing` | `C-c C-r` / `C-x C-v` / `ESC`（line view 回 surface） |
| `set-font-size` | `C-+` / `C--` / `C-0` |
| `execute-extended-command` / `list-chats` | `M-x` / `C-x l` |
| `chat-transcript-buffer` / `new-chat` / `chat-interrupt` | `C-c C-t` / `C-x n` / `C-c C-c` |
| `comment-line` / `uncomment-line` | `M-;` / `C-M-;`（`TAB` 不绑缩进） |
| `list-kill-ring` / `show-document-window` | `C-c C-y` / `C-c v` |
| `goal` / `goal-status` / `goal-pause` / `goal-resume` / `goal-clear` / `plan-mode` / `todos` | `C-c a g/s/p/r/c/m/t` |
| 模式/公式/图片/包/主题等专用命令 | 见 eikon-mode.md、package-system.md 与 `C-h`；其中 `formula-*` 用 `C-c C-e`/`C-c C-@`/`C-c C-A`/`C-c C-+`/`C-c C-a`/`C-c C-x`/`C-c C-v`/`C-c C-;` 等 |

字号命令作用于当前窗口并把绝对值同步给新造的 document surface：`C-+`/`C--` ±1，`C-0`
回初始字号；初始字号默认由 UI scale 算出，可用 `EIKONAL_FONT_SIZE=8..200` 覆盖。也可在
`~/.eikonal.d/config.lisp` 用 `(eikonal.editor.base:set-initial-font-size 20)` 设置，
`M-x save-font-size` 追加当前字号；`show-noted-errors` / `reset-noted-errors` 查看/清空被
`WITH-NOTED-ERRORS` 吞掉的错误；字体族 `set-body-font-family` / `set-chat-font-family` /
`set-chat-code-font-family`、profile `define-font-profile` + `M-x set-font-profile`。

`save-buffer` / `write-file` 的 M-x 入口按**当前页面**分派：省略 `:buffer` 时问主编辑区
session，`.md`/`.eikon` tree document 与普通缓冲区同一条；显式给 `:buffer` 只作用于该
缓冲区。`toggle-read-only` 无参数、总是作用于当前页面；`C-x C-q` 同时翻 session 与 tree
document / buffer 的只读标志。旧 `com-*` 仍在镜像里但标为 `:internal`。

`C-x C-f` 开文件走标签槽：文件已有标签就切回、不重读，否则新建标签；`C-x b` 的补全和
`C-x C-b` 清单覆盖所有标签（buffer / tree / builder 页面），`C-M-W` 关闭当前标签
（最后一张以新 scratch 接替）。标签条策略由 `M-x cycle-tab-bar-visibility` 切换
（默认始终显示）；标签模型与视图快照见 [architecture.md](architecture.md) §3.1.1。

## 3. 边界与 M-x 参数选择

- M-x 候选过滤：`COMMAND-LINE-ENTRIES-OF-TABLE` 只保留 `COMMAND-VISIBLE-P`；
- C-h f/w/b/a 的候选/按键表过滤内部命令；`FIND-COMMAND-BY-NAME` 不把内部命令当用户名字
  解析；`BIND-USER-KEY` 拒绝非 `:user` 命令；`DEFINE-USER-COMMAND` 拒绝 `COM-` 前缀；
- 命令可见性/元数据由 `check-api-surface` 与 `eikonal.editor.api` 的导出面覆盖。
- M-x 选完命令后，所有必填参数都有补全候选（`mode` / `minor-mode` / `(member ...)` /
  `(or ...)` / `(completion ...)`）时，参数改用 `prompt-session` 的 chooser card 逐个
  选择，仍走同一条 `execute-frame-command`；有自由文本/节点/整数等无候选参数的命令仍走
  `READ-COMMAND-ARGUMENTS`；键绑定、Lisp、agent 的显式参数不弹。
- `M-x open-anything`：一个 prompt 挂 files / buffers / commands / symbols / chats 五个
  source；Enter 跑当前 source 默认 action，Tab 循环多个 action。prompt/chooser 在
  [prompt.lisp](../code/gui/clim-esa/prompt.lisp)、
  [chooser-pane.lisp](../code/gui/clim-esa/chooser-pane.lisp)、
  [open-anything.lisp](../code/gui/clim-esa/open-anything.lisp)；选择协议的
  `prompt-session` / `prompt-source` 等符号目前导出在 `eikonal.editor.base`，还没进
  `eikonal.editor.api`。

## 4. 命令元数据（安全级 / 审批 / 撤销组 / agent 可调用）

执行策略只有一份来源：命令层登记的元数据表。`DEFINE-USER-COMMAND`（以及
`DEFINE-INTERNAL-COMMAND` / `DEFINE-COMMAND`）的 name-and-options 可写
`:safety`（`:read`/`:write`/`:destructive`，默认 `:write`）、`:approval`
（`:never`/`:ask`，默认 `:ask`）、`:undo-group`（默认 nil）、`:agent-callable`
（`:yes`/`:no`/`:conditional`，默认 `:no`）、`:condition`（字符串）与
`:condition-predicate`（`(lambda (frame) ...)` 或函数符号，缺省「缓冲区必须已有文件」）。

- 这些键在宏展开时被摘掉、不传给 CLIM；**缺省 fail-closed**：没登记的命令
  `platform-command-policy` 给 `:callable :no`、`:approval :ask`、`:safety :write` 并标
  `:declared nil`；内部命令永远 `:callable :no`。
- `platform-command-plist` / `platform-commands` / `platform-command` 直接读该元数据
  （`C-h` 显示名/按键/来源仍走 `help-data`），`platform.lisp` 不再保留业务白名单表。
- 直接用 `eikonal.clim:define-command` 的命令用
  `eikonal.editor.base:register-command-metadata` 登记同名字段，非法值加载期报错。
- `PLATFORM-CALL-COMMAND` 执行前检查 `:agent-callable` 与 `:condition`，拒绝时
  `COMMAND_NOT_AGENT_CALLABLE` / `COMMAND_ARGS_UNSUPPORTED`。

### 4.1 命令结果

命令边界（`gui-commands.lisp` 的 `execute-frame-command :around`）同时产出
`COMMAND-OUTCOME`：撤销分组、document 事务、`after-command-hook` 仍在同一处。成功形如
`(:status :ok :command "…" :args ... :value ... :undo-group t)`，失败形如
`(:status :failed :code "COMMAND_FAILED" :message "…" :recoveries
((:name :retry :label "…")))`。

- 键盘/M-x/脚本没有外部结果对象，最近一条落在 frame 的 `FRAME-LAST-COMMAND-OUTCOME`
  （帧交接命令不覆盖）；agent 走 `EXECUTE-COMMAND` 拿到同一个对象，命令体失败不抛字符串，
  `PLATFORM-CALL-COMMAND` 抛 `COMMAND-FAILED`（条件带完整 outcome）。
- `:recoveries` 只收**关键字命名**的 restart（CLIM 自己的 `ABORT`/`CONTINUE` 不算业务
  恢复项）；人机交互时 `*COMMAND-RESTART-CHOOSER*` 在迷你缓冲列恢复项、选中即
  `invoke-restart`（真实窗口在 `run.lisp` 设成 `:prompt`）；agent 用
  `PLATFORM-CALL-COMMAND … :recovery NAME` 重调。
- 已挂 restart：只读 `:allow-once`、保存冲突 `:overwrite`/`:save-as`/`:cancel`、坏页面
  `:open-source`、包加载失败 `:skip`、损坏快照 `:discard`；命令边界自身还提供
  `:retry`/`:continue`/`:use-value`/`:skip`/`:abort`。
- 错误分类、哪些条件可以吞、restart 由哪一层选择见
  [error-policy.md](error-policy.md)。

## 5. 还没做

- 其余包仍按同一约定迁移；其余用户命令保持 fail-closed，要放开就在命令定义处加声明。
- `DEFINE-MODE :keys` 还没有强制用户命令校验；`eikonal.editor.api` 已导出
  `define-user-command` / `bind-user-key` / `user-command-p`，
  `register-command-metadata` / `command-metadata` 仍在 `eikonal.editor.base`。
- `USER-COMMAND-P` 只是可见性/契约，不是 Lisp 访问控制；用户仍可用 `::` 调内部符号。
