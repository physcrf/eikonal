;;; 审计：命令接受块路径参数（Q3-G2a 第一片）。
;;;
;;;   sbcl --non-interactive --load check-block-arguments.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 「命令能不能直接指向一个块？」——路径字符串（"1" / "1.0"）按当前 document 解析成
;;; 块节点，交给声明 `(block 'block ...)` 的命令；非法路径要在迷你缓冲里报诊断，
;;; 而不是把字符串硬塞进去。
;;;
;;; 判据
;;; ----
;;;   * 至少 3 个命令声明 `block` 参数（copy-block / describe-block / mark-block）；
;;;   * 合法路径解析出的节点与 `DOCUMENT-NODES` 里那个 eq；
;;;   * 非法路径（越界 / 非数字 / 负数 / 空串 / 不是块）都有诊断；
;;;   * 没有 document 上下文时明确报错（不会静默退化成字符串）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  ;; presentation 的记录守卫要在 raster 流上验（它不 recording）。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun parse-error-message (ptype text &key document)
  (handler-case
      (progn (eikonal.editor.base::parse-command-argument
              ptype text nil :document document)
             nil)
    (error (condition) (princ-to-string condition))))

(defun probe-document ()
  "一个带代码块的 Markdown 树文档（块在顶层，路径好写）。"
  (let ((path (merge-pathnames "eikonal-block-args-probe.md"
                               (uiop:temporary-directory))))
    (unwind-protect
         (progn
           (with-open-file (out path :direction :output :if-exists :supersede
                                     :external-format :utf-8)
             (write-string "# 标题

正文一段。

```lisp
(+ 1 2)
```

结尾。
" out))
           (eikonal.markdown:markdown-tree-load path))
      (ignore-errors (delete-file path)))))

(let* ((document (probe-document))
       (nodes (eikonal.document:document-nodes document))
       (block-index (position-if (lambda (node)
                                   (eq (eikonal.document:node-kind node) :block))
                                 nodes)))
  (check "探针文档里至少有一个块" (and block-index t) block-index)

  (let* ((block (eikonal.document:document-node-at document block-index))
         (parsed (eikonal.editor.base::parse-command-argument
                  'eikonal.editor.base::block
                  (format nil "~d" block-index) nil :document document)))
    (check "合法路径解析出的块与文档里的那个 eq" (eq block parsed)
           (format nil "index ~d" block-index)))

  (check "越界路径有诊断"
         (let ((message (parse-error-message 'eikonal.editor.base::block "99"
                                            :document document)))
           (and message (search "没有节点" message)))
         (parse-error-message 'eikonal.editor.base::block "99" :document document))
  (check "非数字段有诊断"
         (let ((message (parse-error-message 'eikonal.editor.base::block "x"
                                            :document document)))
           (and message (search "不是整数" message)))
         (parse-error-message 'eikonal.editor.base::block "x" :document document))
  (check "负数段有诊断"
         (let ((message (parse-error-message 'eikonal.editor.base::block "-1"
                                            :document document)))
           (and message (search "负数" message)))
         (parse-error-message 'eikonal.editor.base::block "-1" :document document))
  (check "空串有诊断"
         (let ((message (parse-error-message 'eikonal.editor.base::block ""
                                            :document document)))
           (and message (search "空串" message)))
         (parse-error-message 'eikonal.editor.base::block "" :document document))
  (check "不是块节点有诊断"
         (let* ((text-index (position-if (lambda (node)
                                           (not (eq (eikonal.document:node-kind node)
                                                    :block)))
                                         nodes))
                (message (and text-index
                              (parse-error-message 'eikonal.editor.base::block
                                                   (format nil "~d" text-index)
                                                   :document document))))
           (and message (search "不是块节点" message)))
         "顶层非块节点")
  (check "没有 document 上下文时明确报错"
         (let ((message (parse-error-message 'eikonal.editor.base::block "0")))
           (and message (search "需要一个 document" message)))
         (parse-error-message 'eikonal.editor.base::block "0"))

  (let ((recorded :unset))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 40 :height 40)
      (setf recorded (eikonal.editor.base::present-block-path #(0) stream 0 0 10 10)))
    (check "present-block-path 在非 recording 流上不记也不报错"
           (null recorded)
           (format nil "recorded=~s" recorded)))

  ;; 悬停高亮：块（表格行/代码卡/引用）不做 CLIM 的默认描框 —— 表格行挨得紧，描出来
  ;; 看着就是「上一行亮了」（用户 2026-11-19）。判断走同一处策略（见 GUI-COMMANDS）。
  (check "块 presentation 不做悬停高亮"
         (eikonal.editor.base::%presentation-highlight-suppressed-p
          'eikonal.editor.base::document-block-path))
  (check "文本区的 BLANK-AREA 仍然被吃掉"
         (eikonal.editor.base::%presentation-highlight-suppressed-p
          'eikonal.clim:blank-area))
  (check "别的类型（行内对象等）不受影响"
         (not (eikonal.editor.base::%presentation-highlight-suppressed-p 't)))

  (check "block-node-for-path：路径解析回同一个块"
         (eq (eikonal.document:document-node-at document block-index)
             (eikonal.editor.base::block-node-for-path
              (eikonal.editor.base::parse-block-path-string
               (format nil "~d" block-index))
              document))
         (format nil "index ~d" block-index))
  (check "block-node-for-path：越界路径有诊断"
         (let ((message (handler-case
                            (progn (eikonal.editor.base::block-node-for-path
                                    #(99) document)
                                   nil)
                          (error (condition) (princ-to-string condition)))))
           (and message (search "没有节点" message)))
         "path #(99)")
  (check "block-node-for-path：非块节点有诊断"
         (let* ((text-index (position-if (lambda (node)
                                           (not (eq (eikonal.document:node-kind node)
                                                    :block)))
                                         nodes))
                (message (and text-index
                              (handler-case
                                  (progn (eikonal.editor.base::block-node-for-path
                                          (vector text-index) document)
                                         nil)
                                (error (condition) (princ-to-string condition))))))
           (and message (search "不是块节点" message)))
         "非块节点")

  (check "三个块命令都声明 agent-callable"
         (every (lambda (name)
                  (eq :yes (getf (eikonal.editor.base::command-metadata name)
                                 :agent-callable)))
                (list 'eikonal.editor.base::copy-block
                      'eikonal.editor.base::describe-block
                      'eikonal.editor.base::mark-block))
         "copy-block / describe-block / mark-block")

  (check "agent 用路径参数解析到同一个块（platform-convert-command-args）"
         (let ((values (eikonal.editor.base::platform-convert-command-args
                        'eikonal.editor.base::describe-block
                        (list (format nil "~d" block-index))
                        :document document)))
           (eq (eikonal.document:document-node-at document block-index)
               (first values)))
         (format nil "path ~d" block-index))

  (let ((commands (list 'eikonal.editor.base::copy-block
                        'eikonal.editor.base::describe-block
                        'eikonal.editor.base::mark-block)))
    (dolist (name commands)
      (let* ((command (find name (eikonal.editor.base::help-all-commands)))
             (arg (and command
                       (first (eikonal.editor.base::command-required-args command))))
             (ptype (and arg (eval (second arg)))))
        (check (format nil "~a 声明了 block 参数" name)
               (and ptype (string-equal "BLOCK" (symbol-name ptype)))
               ptype)))))

;;; 用户 2026-11-16：`C-h .` 曾经写成 presentation translator 的**序列手势**
;;; `((#\h :control) (#\.))`；这套 CLIM 的 translator 只支持一个手势，序列会被原样
;;; 存下来，然后 EVENT-MATCHES-GESTURE-NAME-P / GESTURES-FOR-POINTER-DOCUMENTATION
;;; 把它当手势名去查 —— 鼠标划过块就在迷你缓冲里报「... is not a valid gesture name」。
;;; 现在它是普通命令绑定；这里按**真实派发**（逐级前缀子表）查一遍，盯住别再退回 translator。
(let ((failures 0))
  (flet ((key-event (char &optional (mods 0))
           (make-instance 'eikonal.clim:key-press-event
                          :sheet nil :x 0 :y 0 :modifier-state mods
                          :key-name :ignore :key-character char)))
    (let* ((item (eikonal.esclados.command-processor::find-gestures-with-inheritance
                  (list (key-event #\h eikonal.clim.internals::+control-key+)
                        (key-event #\.))
                  'eikonal.editor.base::global-table))
           (name (and item (first (eikonal.clim:command-menu-item-value item)))))
      (if (eq name 'eikonal.editor.base::com-describe-block-at-caret)
          (format t "~&@@@ 通过 C-h . 是命令绑定（不是 translator）~%")
          (progn (incf failures)
                 (format t "~&@@@ 失败 C-h . 是命令绑定（不是 translator）：得到 ~s~%"
                         name)))))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

(unless (report-audit :label "块路径参数")
  (uiop:quit 1))
(format t "~&@@@ BLOCK-ARGUMENTS-OK~%")
(finish-output)
