;;; 变异自检的种子（数据文件，由 dev/audits/mutation-check.lisp 读）。
;;; 字段：:id / :audit / :file / :find / :replace / :why。

(
(:id "document-revision-not-bumped" :audit "document-transaction" :file "code/document/notify.lisp" :find
 "(incf (document-revision document))" :replace "(document-revision document)" :why
 "编辑不推进 revision：document 审计的「自由编辑之后 revision 是 1」必须红")
(:id "document-transaction-not-committed" :audit "document-transaction" :file
 "code/document/transaction.lisp" :find "(multiple-value-prog1 (funcall function)
                      (setf completed-p t)
                      (document-transaction-commit document transaction))"
 :replace "(multiple-value-prog1 (funcall function)
                      (setf completed-p t)
                      (values))"
 :why "事务正常返回却不提交：revision/监听者/撤销历史全不更新")
(:id "document-transaction-not-rolled-back" :audit "document-transaction" :file
 "code/document/transaction.lisp" :find "(unless completed-p
                   (document-transaction-rollback document transaction))"
 :replace "(unless completed-p
                   (values))"
 :why "抛错后不回滚：正文/注解/revision 都回不到原样，回滚那组断言必须红")
(:id "fold-group-wraps-single-item" :audit "fold" :file "code/fold/group.lisp" :find "(if (null (rest run))"
 :replace "(if nil" :why "单个可折项也被包成单元素列表：聊天/折叠模板的旧形状假设会跟着错")
(:id "decoration-insert-at-start-does-not-shift" :audit "decoration-editing" :file
 "code/base/decorations-edit.lisp" :find "(if (<= column start) (+ start count) start)" :replace
 "(if (< column start) (+ start count) start)" :why "在 span 起点插入时不右移：Emacs 文本属性语义破了（起点插入在 span 外）")
(:id "completion-common-prefix-uses-mismatch" :audit "buffer-switch" :file "code/base/completion.lisp" :find
 "(char= (char string i) (char first i))" :replace "(char/= (char string i) (char first i))" :why
 "公共前缀退化成「第一个不同字符的位置」，补全只剩空串")
(:id "kill-ring-pushes-empty-fragment" :audit "kill-ring" :file "code/base/kill-ring.lisp" :find
 "(unless (doc:fragment-empty-p fragment)" :replace "(progn" :why "空片段也进环：缓冲区末尾按一下 C-k 会把上一条 kill 顶掉")
(:id "internal-commands-visible-in-mx" :audit "command-layer" :file
 "code/gui/clim-esa/base/command-source.lisp" :find "(not (internal-command-p name)))" :replace
 "(progn name t))" :why "所有内部命令都进了用户入口：M-x/帮助/用户键绑定会被 COM- 命令淹没")
(:id "buffer-modified-p-always-true" :audit "file-io" :file "code/base/file-io.lisp" :find
 "(not (equal (document-form (document-of-buffer buffer))
              (buffer-saved-document buffer))))"
 :replace "(not (null (document-form (document-of-buffer buffer)))))" :why "「盘上就是现在这份」之后仍算有改动：每次保存都提示未保存")
(:id "text-mode-loses-txt-suffix" :audit "text-mode" :file "code/base/text-mode.lisp" :find
 "(define-file-type (\"txt\" \"text\") text-mode)" :replace "(define-file-type (\"text\") text-mode)" :why
 ".txt 不再自动选 text-mode：打开纯文本落到 fundamental，能力集不对")
(:id "legacy-layout-call-returns" :audit "layout-authority" :file "code/typesetting/metrics.lisp" :find
 "(cl:in-package #:eikonal.typesetting)" :replace "(cl:in-package #:eikonal.typesetting)

(defun mutation-probe (document) (layout-document document))"
 :why "旧布局入口 LAYOUT-DOCUMENT 被重新调用：布局又从 Cluffer 行来，绕过 document")
(:id "typesetting-char-width-drifts" :audit "typesetting-parity" :file "code/typesetting/metrics.lisp" :find
 "(char-width 8.0 :type real)" :replace "(char-width 9.0 :type real)" :why
 "字符宽度漂了：冻结的几何 fixture（行数/每行 y/text-box 宽度）必须红")
(:id "api-surface-version-zero" :audit "api-surface" :file "code/api/surface.lisp" :find
 "(defparameter +api-surface-version+ 14" :replace "(defparameter +api-surface-version+ 0" :why
 "分层表版本不是正整数：分层变更无法记账，稳定面承诺失去锚点")
(:id "default-capabilities-lose-selection" :audit "document-capabilities" :file
 "code/base/mode-document.lisp" :find "  '(:text.edit :selection :copy)" :replace "  '(:text.edit :copy)"
 :why "默认能力少了 :SELECTION：fundamental 模式里选不了、复制不了")
(:id "position-map-insertion-at-point-stays" :audit "document-model" :file
 "code/document/protocol-position.lisp" :find "       (if (and (= (length path) insert-depth)
                (zerop (document-position-offset position))
                (not advance))"
 :replace "       (if (and (= (length path) insert-depth)
                (zerop (document-position-offset position)))"
 :why "插入点的位置默认不前移（ADVANCE 语义丢了）：编辑后光标留在插入的节点前")
(:id "annotation-projects-zero-length" :audit "annotation-authority" :file "code/base/text-buffer-decorations.lisp"
 :find "                  (decoration-end-line decoration)
                  (decoration-end-column decoration))))"
 :replace "                  (decoration-start-line decoration)
                  (decoration-start-column decoration))))"
 :why "注解终点用了起点：投影出来的 annotation 是零长度，样式整段丢失")
(:id "hook-depth-order-reversed" :audit "runtime-registry" :file "code/base/hooks.lisp" :find
 "(stable-sort (copy-list entries) #'< :key #'%entry-depth)" :replace
 "(stable-sort (copy-list entries) #'> :key #'%entry-depth)" :why "钩子按深度倒序跑：before/after 钩子的顺序整个反了")
(:id "init-file-primary-path-wrong" :audit "init-file" :file "code/gui/clim-esa/init-file.lisp" :find
 "(merge-pathnames +init-file-name+" :replace "(merge-pathnames \".eikonalrc\"" :why
 "初始化文件首选路径从 ~/.eikonal.d/config.lisp 退回首选的兜底位置")
(:id "abort-hook-registration-removed" :audit "keybindings" :file "code/gui/clim-esa/chat/chat-commands.lisp"
 :find "(pushnew 'cancel-selection cmd:*abort-hooks*)" :replace "(values)" :why
 "C-g 取消选区的 abort 钩子没注册：这条断言以前只打印「失败」不计退出码（Q1-A1 的发现），补强后必须红")
(:id "layout-authority-box-loses-node" :audit "layout-authority" :file "code/typesetting/engine-lines.lisp"
 :find "                              node-index" :replace "                              0" :why
 "文本盒的节点下标被写成 0：第二个 text-run 的盒会挂到第一个节点上，行为级断言必须红")
(:id "inline-object-box-loses-node-index" :audit "typesetting-parity" :file
 "code/typesetting/engine-lines.lisp" :find "(setf (box-node-index box) node-index)" :replace
 "(setf (box-node-index box) -1)" :why "行内对象盒不记节点下标：命中/选区与 fixture 里的对象盒断言都会红")
(:id "mx-lists-internal-commands" :audit "command-layer" :file "code/gui/clim-esa/extended-command.lisp"
 :find "                  (command-visible-p command))" :replace "                  t)" :why
 "M-x 候选不过滤可见性：内部命令漏进用户入口，集合级断言必须红")
(:id "listener-error-propagates" :audit "document-transaction" :file "code/document/notify.lisp" :find
 "      (error (condition)
        (format *error-output*"
 :replace "      (error (condition)
        (declare (ignore condition))
        (error \"listener failed\")
        (format *error-output*"
 :why "监听者错误重新抛出：编辑会「改成了却报错」，后面的监听者也收不到通知（Q1-A1 候选 #9 的反例）")
(:id "group-member-marker-dropped" :audit "chat-fold" :file "code/chat/message-node-session.lisp" :find
 "(extra (when group-member '(:group-member t)))" :replace "(extra nil)" :why
 "展开的过程串成员行丢掉 :GROUP-MEMBER：绘制层不会缩进、光标归属也会错（Q1-A1 候选 #7 的反例）")
(:id "api-surface-duplicate-entry" :audit "api-surface" :file "code/api/surface.lisp" :find
 "BOX-DEPTH BOX-HEIGHT BOX-WIDTH" :replace "BOX-DEPTH BOX-HEIGHT BOX-WIDTH BOX-X" :why
 "分层表里同一个符号出现两次：一一对应与签名摘要两条断言都必须红")
(:id "help-follow-does-not-navigate" :audit "help" :file "code/gui/clim-esa/help-buffer-commands.lisp" :find
 "(help-show-topic target)" :replace "(values)" :why "跟随帮助链接不切主题：RET 看起来没反应（Q1-A1 候选 #6 的反例）")
(:id "typeset-ignores-width" :audit "chat-surface" :file "code/typesetting/engine-document.lisp" :find
 "(let* ((width (if *soft-wrap-p* width most-positive-fixnum))" :replace "(let* ((width 4000.0)" :why
 "排版忽略给定宽度：窄窗里一行会溢出画布（Q1-A1 候选 #12 的反例）")
(:id "greedy-wraps-ignoring-breakpoints" :audit "soft-wrap" :file "code/typesetting/engine-lines.lisp" :find
 "((breakable-p index)" :replace "(t" :why "贪心断行不看断点：注解切开的词会从中间断开（C1 第二切片的反例）")
(:id "close-guard-always-discards" :audit "buffer-switch" :file "code/gui/clim-esa/buffer-switch.lisp"
 :find "(case (ask-kill-modified-buffer buffer frame)" :replace "(case :discard" :why
 "关缓冲区时不问直接丢弃：Cancel 必须让 close-buffer 返回 NIL，审计必须红")
(:id "autosave-modified-ignored" :audit "main-surface" :file "code/gui/clim-esa/autosave.lisp"
 :find "(base:tree-document-modified-p document)" :replace "nil" :why
 "tree session 不管改没改都跳过：树文档快照永远不写，审计必须红")
(:id "autosave-format-as-text" :audit "main-surface" :file "code/gui/clim-esa/autosave.lisp"
 :find ":document path" :replace ":text path" :why
 "树文档快照把 format 写成 :text：恢复时不会走 tree 路径，审计必须红")
(:id "save-buffer-file-return-nil" :audit "buffer-switch" :file "code/gui/clim-esa/files.lisp"
 :find "          (write-buffer-to-path buffer path)
          (mini:display-message \"已保存：~a\" (namestring path))
          path)"
 :replace "          (write-buffer-to-path buffer path)
          (mini:display-message \"已保存：~a\" (namestring path))
          nil)" :why
 "正常保存不返回路径：关闭确认把「已保存」当取消，Save 分支审计必须红")
(:id "autosave-v1-header-rejected" :audit "main-surface" :file "code/gui/clim-esa/autosave.lisp"
 :find "(unless (or v2-p (and header (string= header +autosave-header-v1+)))" :replace "(unless v2-p" :why
 "v1 三行头快照被拒：旧快照读不回来，v1 兼容审计必须红")
(:id "autosave-skips-document-editor" :audit "main-surface" :file "code/gui/clim-esa/autosave.lisp"
 :find "(if (typep frame 'document-editor)" :replace "(if nil" :why
 "在独立 document-editor frame 上 autosave-now 不走自己的 session：独立 .md/.eikon 页面永远没有快照，审计必须红")
(:id "autosave-disable-skips-document-editor" :audit "main-surface" :file "code/gui/clim-esa/autosave.lisp"
 :find "(or (typep frame 'eikonal) (typep frame 'document-editor))" :replace "(typep frame 'eikonal)" :why
 "关窗钩子只认 eikonal：独立 tree frame 关闭前不再拍最后一拍，审计必须红")
(:id "close-buffer-command-passes-nil" :audit "main-surface" :file "code/gui/clim-esa/buffer-switch.lisp"
 :find "(if buffer
        (close-buffer buffer eikonal.clim:*application-frame* :confirm t)
        (mini:display-message \"没有可关闭的缓冲区\"))" :replace
 "(close-buffer (frame:current-buffer) eikonal.clim:*application-frame* :confirm t)" :why
 "C-M-W 没有当前缓冲区时又把 NIL 交给 close-buffer：buffer-read-only-p NIL 会报 NO-APPLICABLE-METHOD，审计必须红")
)
