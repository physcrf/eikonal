# 变异自检报告（最近一次）

- 时间：2026-11-14 18:20:20
- HEAD：`8d8b28a2a5e887747b7b1cb79283d7320430b5b6`
- 结果：**36/36 变红**（100.0%%）；没变红 0，跑不起来 0。

| 种子 | 审计 | 结果 | 耗时 | 抓到的断言 | 为什么 |
| --- | --- | --- | --- | --- | --- |
| `document-revision-not-bumped` | `document-transaction` | 红 | 2.4s | @@@ 失败 自由编辑之后 revision 是 1 | 编辑不推进 revision：document 审计的「自由编辑之后 revision 是 1」必须红 |
| `document-transaction-not-committed` | `document-transaction` | 红 | 2.5s | @@@ 失败 自由编辑之后 revision 是 1 | 事务正常返回却不提交：revision/监听者/撤销历史全不更新 |
| `document-transaction-not-rolled-back` | `document-transaction` | 红 | 2.5s | @@@ 失败 回滚恢复正文 | 抛错后不回滚：正文/注解/revision 都回不到原样，回滚那组断言必须红 |
| `fold-group-wraps-single-item` | `fold` | 红 | 2.4s | @@@ 失败 混合时不可折项各一项、连续可折项并成一组 | 单个可折项也被包成单元素列表：聊天/折叠模板的旧形状假设会跟着错 |
| `decoration-insert-at-start-does-not-shift` | `decoration-editing` | 红 | 9.5s | @@@ 失败 在 span 起点插入 -> span 右移  (1 4) | 在 span 起点插入时不右移：Emacs 文本属性语义破了（起点插入在 span 外） |
| `completion-common-prefix-uses-mismatch` | `buffer-switch` | 红 | 8.9s | @@@ 失败 多个候选：补到最长公共前缀  "" T | 公共前缀退化成「第一个不同字符的位置」，补全只剩空串 |
| `kill-ring-pushes-empty-fragment` | `kill-ring` | 红 | 11.0s | @@@ 失败 空片段不进环（缓冲区末尾 C-k 不该顶掉上一条）  ("" "first") | 空片段也进环：缓冲区末尾按一下 C-k 会把上一条 kill 顶掉 |
| `internal-commands-visible-in-mx` | `command-layer` | 红 | 9.9s | @@@ 失败 内部命令不在 HELP-ALL-COMMANDS 里 | 所有内部命令都进了用户入口：M-x/帮助/用户键绑定会被 COM- 命令淹没 |
| `buffer-modified-p-always-true` | `file-io` | 红 | 10.5s | @@@ 失败 记下「盘上就是现在这份」之后不算有改动 | 「盘上就是现在这份」之后仍算有改动：每次保存都提示未保存 |
| `text-mode-loses-txt-suffix` | `text-mode` | 红 | 8.9s | @@@ 失败 .txt 自动选 text-mode | .txt 不再自动选 text-mode：打开纯文本落到 fundamental，能力集不对 |
| `legacy-layout-call-returns` | `layout-authority` | 红 | 2.8s | @@@ 失败 没有旧 layout-document / draw-document 调用  code/typesetting/metrics.lisp | 旧布局入口 LAYOUT-DOCUMENT 被重新调用：布局又从 Cluffer 行来，绕过 document |
| `typesetting-char-width-drifts` | `typesetting-parity` | 红 | 2.6s | @@@ 失败 窄宽度 4 行且几何与 fixture 一致  ((0.0 (("alpha" 0.0 45.0))) (14.0 (("beta" 0.0 36.0))) | 字符宽度漂了：冻结的几何 fixture（行数/每行 y/text-box 宽度）必须红 |
| `api-surface-version-zero` | `api-surface` | 红 | 10.2s | @@@ 失败 分层表版本是正整数 | 分层表版本不是正整数：分层变更无法记账，稳定面承诺失去锚点 |
| `default-capabilities-lose-selection` | `document-capabilities` | 红 | 10.1s | @@@ 失败 默认 mode 的能力是 :TEXT.EDIT / :SELECTION / :COPY | 默认能力少了 :SELECTION：fundamental 模式里选不了、复制不了 |
| `position-map-insertion-at-point-stays` | `document-model` | 红 | 3.6s | @@@ 失败 插入点本身默认后移（ADVANCE 缺省为真） | 插入点的位置默认不前移（ADVANCE 语义丢了）：编辑后光标留在插入的节点前 |
| `annotation-projects-zero-length` | `annotation-authority` | 红 | 3.4s | @@@ 失败 decoration 投影成一条 annotation | 注解终点用了起点：投影出来的 annotation 是零长度，样式整段丢失 |
| `hook-depth-order-reversed` | `runtime-registry` | 红 | 10.0s | @@@ 失败 钩子按深度从小到大跑，重复挂只留一份  (LATE MID EARLY) | 钩子按深度倒序跑：before/after 钩子的顺序整个反了 |
| `init-file-primary-path-wrong` | `init-file` | 红 | 8.9s | @@@ 失败 初始化文件首选路径就是 ~/.eikonal.d/config.lisp | 初始化文件首选路径从 ~/.eikonal.d/config.lisp 退回首选的兜底位置 |
| `abort-hook-registration-removed` | `keybindings` | 红 | 7.3s | @@@ 失败数 = 0 | C-g 取消选区的 abort 钩子没注册：这条断言以前只打印「失败」不计退出码（Q1-A1 的发现），补强后必须红 |
| `layout-authority-box-loses-node` | `layout-authority` | 红 | 2.7s | @@@ 失败 盒文本是那个节点文本的子串（下标不会全体指向同一个节点）  (("alpha" 0) ("second" 0)) | 文本盒的节点下标被写成 0：第二个 text-run 的盒会挂到第一个节点上，行为级断言必须红 |
| `inline-object-box-loses-node-index` | `typesetting-parity` | 红 | 2.6s | @@@ 失败 行内对象盒的节点下标是 1（不是 -1、也不是文字节点）  (0 -1 2) | 行内对象盒不记节点下标：命中/选区与 fixture 里的对象盒断言都会红 |
| `mx-lists-internal-commands` | `command-layer` | 红 | 8.8s | @@@ 失败 M-x 候选只含可见命令 | M-x 候选不过滤可见性：内部命令漏进用户入口，集合级断言必须红 |
| `listener-error-propagates` | `document-transaction` | 红 | 2.4s |  | 监听者错误重新抛出：编辑会「改成了却报错」，后面的监听者也收不到通知（Q1-A1 候选 #9 的反例） |
| `group-member-marker-dropped` | `chat-fold` | 红 | 3.7s | @@@ 失败 展开：过程串成员行都带 :GROUP-MEMBER | 展开的过程串成员行丢掉 :GROUP-MEMBER：绘制层不会缩进、光标归属也会错（Q1-A1 候选 #7 的反例） |
| `api-surface-duplicate-entry` | `api-surface` | 红 | 9.3s | @@@ 失败 分层表没有重复归类  ("BOX-X" "BOX-X") | 分层表里同一个符号出现两次：一一对应与签名摘要两条断言都必须红 |
| `help-follow-does-not-navigate` | `help` | 红 | 24.1s | @@@ 失败 跟随链接会切到目标主题  (:KEY | 跟随帮助链接不切主题：RET 看起来没反应（Q1-A1 候选 #6 的反例） |
| `typeset-ignores-width` | `chat-surface` | 红 | 20.6s | @@@ 失败 宽度 320 能排版，且每行不超过窗宽（不可断的单盒除外）  2 行 | 排版忽略给定宽度：窄窗里一行会溢出画布（Q1-A1 候选 #12 的反例） |
| `greedy-wraps-ignoring-breakpoints` | `soft-wrap` | 红 | 2.6s | @@@ 失败 贪心只在断点处换行（注解切开的词不断开）  starts=(0 1 3) opps=(0 2 3 4) | 贪心断行不看断点：注解切开的词会从中间断开（C1 第二切片的反例） |
| `close-guard-always-discards` | `buffer-switch` | 红 | 7.9s | @@@ 失败 Cancel 不放行，缓冲区还在 | 关缓冲区时不问直接丢弃：Cancel 必须让 close-buffer 返回 NIL，审计必须红 |
| `autosave-modified-ignored` | `main-surface` | 红 | 44.3s | @@@ 失败 tree session 写出快照 | tree session 不管改没改都跳过：树文档快照永远不写，审计必须红 |
| `autosave-format-as-text` | `main-surface` | 红 | 42.5s | @@@ 失败 tree 快照格式是 :document | 树文档快照把 format 写成 :text：恢复时不会走 tree 路径，审计必须红 |
| `save-buffer-file-return-nil` | `buffer-switch` | 红 | 5.6s | @@@ 失败 Save 放行并真的写盘  NIL | 正常保存不返回路径：关闭确认把「已保存」当取消，Save 分支审计必须红 |
| `autosave-v1-header-rejected` | `main-surface` | 红 | 37.3s |  | v1 三行头快照被拒：旧快照读不回来，v1 兼容审计必须红 |
| `autosave-skips-document-editor` | `main-surface` | 红 | 42.5s | @@@ 失败 独立 tree frame 被 autosave-now 扫到 | 在独立 document-editor frame 上 autosave-now 不走自己的 session：独立 .md/.eikon 页面永远没有快照，审计必须红 |
| `autosave-disable-skips-document-editor` | `main-surface` | 红 | 42.5s | @@@ 失败 关窗前对独立 tree frame 再拍一次 | 关窗钩子只认 eikonal：独立 tree frame 关闭前不再拍最后一拍，审计必须红 |
| `close-buffer-command-passes-nil` | `main-surface` | 红 | 44.2s |  | C-M-W 没有当前缓冲区时又把 NIL 交给 close-buffer：buffer-read-only-p NIL 会报 NO-APPLICABLE-METHOD，审计必须红 |

判定口径见 `dev/audits/mutation-check.lisp` 文件头：审计非零退出且输出里有 `@@@` 行才算变红；编译/加载就挂了（没有 `@@@` 行）算跑不起来，不算证据。
