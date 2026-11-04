# 变异自检报告（最近一次）

- 时间：2026-11-04 22:49:42
- HEAD：`7281623f58c28091f7970b59d37ca596b08d6864`
- 结果：**3/20 变红**（15.0%%）；没变红 17，跑不起来 0。

| 种子 | 审计 | 结果 | 耗时 | 抓到的断言 | 为什么 |
| --- | --- | --- | --- | --- | --- |
| `document-revision-not-bumped` | `document-transaction` | **没红** | 2.0s |  | 编辑不推进 revision：document 审计的「自由编辑之后 revision 是 1」必须红 |
| `document-transaction-not-committed` | `document-transaction` | **没红** | 1.7s |  | 事务正常返回却不提交：revision/监听者/撤销历史全不更新 |
| `document-transaction-not-rolled-back` | `document-transaction` | **没红** | 1.8s |  | 抛错后不回滚：正文/注解/revision 都回不到原样，回滚那组断言必须红 |
| `fold-group-wraps-single-item` | `fold` | **没红** | 1.7s |  | 单个可折项也被包成单元素列表：聊天/折叠模板的旧形状假设会跟着错 |
| `decoration-insert-at-start-does-not-shift` | `decoration-editing` | **没红** | 33.4s |  | 在 span 起点插入时不右移：Emacs 文本属性语义破了（起点插入在 span 外） |
| `completion-common-prefix-uses-mismatch` | `buffer-switch` | **没红** | 3.6s |  | 公共前缀退化成「第一个不同字符的位置」，补全只剩空串 |
| `kill-ring-pushes-empty-fragment` | `kill-ring` | **没红** | 5.7s |  | 空片段也进环：缓冲区末尾按一下 C-k 会把上一条 kill 顶掉 |
| `internal-commands-visible-in-mx` | `command-layer` | **没红** | 4.5s |  | 所有内部命令都进了用户入口：M-x/帮助/用户键绑定会被 COM- 命令淹没 |
| `raw-cluffer-write-outside-allowlist` | `document-write-paths` | 红 | 0.3s | @@@ 失败 raw 写只出现在白名单文件  code/base/file-io.lisp | 绕过 document 协议直接写 Cluffer：撤销/注解/监听者全部不更新 |
| `buffer-modified-p-always-true` | `file-io` | **没红** | 4.4s |  | 「盘上就是现在这份」之后仍算有改动：每次保存都提示未保存 |
| `text-mode-loses-txt-suffix` | `text-mode` | **没红** | 3.7s |  | .txt 不再自动选 text-mode：打开纯文本落到 fundamental，能力集不对 |
| `legacy-layout-call-returns` | `layout-authority` | 红 | 0.3s | @@@ 失败 没有旧 layout-document / draw-document 调用  code/typesetting/metrics.lisp | 旧布局入口 LAYOUT-DOCUMENT 被重新调用：布局又从 Cluffer 行来，绕过 document |
| `typesetting-char-width-drifts` | `typesetting-parity` | **没红** | 1.8s |  | 字符宽度漂了：冻结的几何 fixture（行数/每行 y/text-box 宽度）必须红 |
| `api-surface-version-zero` | `api-surface` | 红 | 3.7s | @@@ 失败 扫描到九个包  0 | 分层表版本不是正整数：分层变更无法记账，稳定面承诺失去锚点 |
| `default-capabilities-lose-selection` | `document-capabilities` | **没红** | 4.4s |  | 默认能力少了 :SELECTION：fundamental 模式里选不了、复制不了 |
| `position-map-insertion-at-point-stays` | `document-model` | **没红** | 2.1s |  | 插入点的位置默认不前移（ADVANCE 语义丢了）：编辑后光标留在插入的节点前 |
| `projection-view-never-syncs` | `document-projection` | **没红** | 4.0s |  | revision 变了也不同步：Cluffer 文档视图永远拿第一次的节点，编辑不可见 |
| `annotation-projects-zero-length` | `annotation-authority` | **没红** | 2.0s |  | 注解终点用了起点：投影出来的 annotation 是零长度，样式整段丢失 |
| `hook-depth-order-reversed` | `runtime-registry` | **没红** | 3.8s |  | 钩子按深度倒序跑：before/after 钩子的顺序整个反了 |
| `init-file-primary-path-wrong` | `init-file` | **没红** | 3.7s |  | 初始化文件首选路径从 ~/.eikonal.d/config.lisp 退回首选的兜底位置 |

判定口径见 `dev/audits/mutation-check.lisp` 文件头：审计非零退出且输出里有 `@@@` 行才算变红；编译/加载就挂了（没有 `@@@` 行）算跑不起来，不算证据。
