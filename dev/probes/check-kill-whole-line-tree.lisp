;;; check-kill-whole-line-tree.lisp --- Shift-C-Backspace 在 tree 文档（.eikon / .md）里
;;; 删整行不再报「跨块编辑未支持」。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-kill-whole-line-tree.lisp
;;;
;;; 用户 2026-12-24：在 derivations.eikon 的正文段落里按 C-S-Backspace 显示「跨块编辑未支持」。
;;; 原因是源码行范围按整篇纯文本偏移算：行尾的换行属于**下一个**顶层节点，映射回来是
;;; 嵌套路径（块内），整行删除就成了跨块编辑，被树编辑层拒掉。
;;; 契约：tree 文档的源码行 = 光标所在的顶层节点（连后面的顶层 line-break）；块内多行
;;; （代码块）时行还在块里，最后一行到块尾不动。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(eikonal.base:define-mode probe-kill-line-mode
    (:description "Probe kill whole line" :lighter "PKL"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-kill-line-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%"
          ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun make-probe-document ()
  "和 derivations.eikon 同形：标题块、line-break、正文 TEXT 节点、单行 paragraph 块、
多行 code 块，各自之间用顶层 line-break 隔开。"
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "Doc Title"))
   :nodes (list
           ;; 1 章节标题块
           (eikonal.document:make-block
            :heading
            (list (eikonal.document:make-text-run "Sec"))
            :attributes (list :level 1))
           ;; 2 换行
           (eikonal.document:make-line-break)
           ;; 3/4 顶层正文 TEXT 节点：相邻两个字符串中间没有换行，排版上同属**一段**
           (eikonal.document:make-text-run "First paragraph text.")
           (eikonal.document:make-text-run "Second sentence in same paragraph.")
           ;; 5 换行
           (eikonal.document:make-line-break)
           ;; 5 单行 paragraph 块（光标在块内 = 嵌套路径）
           (eikonal.document:make-block
            :paragraph
            (list (eikonal.document:make-text-run "Second para")))
           ;; 6 换行
           (eikonal.document:make-line-break)
           ;; 7 多行 code 块：line one / line two
           (eikonal.document:make-block
            :code
            (list (eikonal.document:make-text-run "line one")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "line two")))
           ;; 8 换行
           (eikonal.document:make-line-break)
           ;; 9 尾部 TEXT 节点
           (eikonal.document:make-text-run "Tail"))))

(defun find-text-position (document prefix offset)
  "找到含 PREFIX 的文字节点，返回节点内 OFFSET 处的光标位置。
不写死路径：eikon 文档里顶层正文可能被包进 paragraph 块，节点下标不固定。"
  (labels ((walk (node path)
             (cond
               ((eq (eikonal.document:node-kind node) :text)
                (when (eql 0 (search prefix (eikonal.document:node-text node)))
                  (return-from find-text-position
                    (eikonal.document:document-position-from-path
                     document path
                     (min offset (length (eikonal.document:node-text node)))))))
               (t
                (loop for child in (eikonal.document:node-children node)
                      for i from 0
                      do (walk child (concatenate 'vector path (vector i))))))))
    (loop for i below (eikonal.document:document-node-count document)
          do (walk (eikonal.document:document-node-at document i) (vector i)))
    nil))

(defun kill-at (document prefix offset)
  "在 PREFIX 文字节点的 OFFSET 处放光标，算源码行范围并走真正的 kill-range。
返回 (values 错误信息 结果文档)。"
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-kill-line-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "kill whole line probe")))
    (unwind-protect
         (let ((ok (wait-until
                    (lambda ()
                      (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                        (and pane
                             (eikonal.editor.surface:document-surface-session pane)
                             (eikonal.editor.surface:document-surface-layout pane)))))))
           (unless ok (return-from kill-at (values "frame/session 未就绪" document)))
           (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                  (position (find-text-position document prefix offset)))
             (unless position
               (return-from kill-at (values (format nil "找不到文字节点 ~s" prefix)
                                            document)))
             (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil)
             (let* ((current (eikonal.editor.surface:document-surface-session pane))
                    (doc (eikonal.base:session-document current))
                    (range (eikonal.editor.surface::document-editor-source-line-range
                            pane current)))
               (handler-case
                   (progn
                     (when range
                       (eikonal.editor.surface::%document-editor-kill-range
                        pane current range))
                     (values nil (eikonal.base:session-document current)))
                 (error (e)
                   (values (substitute #\Space #\Newline (princ-to-string e))
                           (eikonal.base:session-document current)))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun run ()
  ;; 1. 正文段落（相邻两个 TEXT 节点 = 一段）：整段连段后换行一起删。
  (multiple-value-bind (err doc)
      (kill-at (make-probe-document) "First paragraph" 0)
    (let ((text (plain doc)))
      (check "正文段落：删整段不报错"
             (null err) (format nil "err=~a" err))
      (check "正文段落：两个相邻字符串都被删，别的行还在"
             (and (null (search "First paragraph text." text))
                  (null (search "Second sentence in same paragraph." text))
                  (search "Second para" text)
                  (search "Tail" text))
             (format nil "text=~s" text))))
  ;; 1b. 光标落在段落第二个节点里，同样整段删。
  (multiple-value-bind (err doc)
      (kill-at (make-probe-document) "Second sentence" 5)
    (let ((text (plain doc)))
      (check "正文段落（光标在后一个节点）：整段都删掉"
             (and (null err)
                  (null (search "First paragraph text." text))
                  (null (search "Second sentence in same paragraph." text))
                  (search "Tail" text))
             (format nil "err=~a text=~s" err text))))
  ;; 2. 单行 paragraph 块（嵌套光标）：整块删掉。
  (multiple-value-bind (err doc)
      (kill-at (make-probe-document) "Second para" 5)
    (let ((text (plain doc)))
      (check "单行 paragraph 块：删整行不报错"
             (null err) (format nil "err=~a" err))
      (check "单行 paragraph 块：整块文字没了，别的行还在"
             (and (null (search "Second para" text))
                  (search "First paragraph text." text)
                  (search "Tail" text))
             (format nil "text=~s" text))))
  ;; 3. 多行代码块的第一行：只删那一行，块还在。
  (multiple-value-bind (err doc)
      (kill-at (make-probe-document) "line one" 2)
    (let ((text (plain doc)))
      (check "代码块第一行：删整行不报错"
             (null err) (format nil "err=~a" err))
      (check "代码块第一行：只删这一行，第二行还在"
             (and (null (search "line one" text))
                  (search "line two" text)
                  (search "Tail" text))
             (format nil "text=~s" text))))
  ;; 4. 代码块最后一行到块尾：不跨出块，不动。
  (multiple-value-bind (err doc)
      (kill-at (make-probe-document) "line two" 2)
    (let ((text (plain doc)))
      (check "代码块最后一行：不跨出块、不报错"
             (and (null err) (search "line two" text) (search "Tail" text))
             (format nil "err=~a text=~s" err text)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (ignore-errors (sb-debug:print-backtrace :count 18))))

(format t "~&@@@ KILL-WHOLE-LINE-TREE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 110 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ KILL-WHOLE-LINE-TREE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ KILL-WHOLE-LINE-TREE-FAILED~%") (uiop:quit 1)))
