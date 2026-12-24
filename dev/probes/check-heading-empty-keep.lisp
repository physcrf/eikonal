;;; check-heading-empty-keep.lisp --- 删空标题不能把标题行删掉；删掉父标题时子标题升级一级。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-heading-empty-keep.lisp
;;;
;;; 用户 2026-12-24：
;;;   "当我删除 sec1 的标题的时候，1.1 应该自动升级，自动从 subsec 升级成 sec。
;;;    另外，当 sec1 标题被删除只剩一个字符的时候，再删除最后这个字符的时候，
;;;    sec1 应该仍然在，相当于一个空标题而不是标题行直接被删除。"
;;;
;;; 契约：
;;;   * 逐字删除一级标题的正文，删到最后一个字符之后，标题块仍然在（空标题、level 不变），
;;;     而不是整行标题被删掉；后面的 1.1 仍然是 1.1。
;;;   * 标题块被删掉时，它下面的子标题（level 更深、直到遇到同级或更浅的标题为止）
;;;     自动升级一级：1.1 subsec → 1 sec。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(eikonal.base:define-mode probe-heading-empty-mode
    (:description "Probe heading empty keep" :lighter "PHE"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-heading-empty-mode))
  '(:text.edit :selection :copy :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
(defvar *notes* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun heading (title level)
  (eikonal.document:make-block
   :heading
   (list (eikonal.document:make-text-run title))
   :attributes (list :level level)))

(defun prefixed-lines (layout)
  "((PREFIX-STRING . LINE-START-POSITION) ...)，按版面顺序。"
  (let ((out nil))
    (loop for line across (eikonal.typesetting:layout-content-lines layout)
          for prefix = (eikonal.typesetting:content-line-prefix line)
          for box = (eikonal.typesetting:content-line-line line)
          when prefix
            do (push (cons (eikonal.typesetting:text-box-string prefix)
                           (eikonal.typesetting:line-box-start-position box))
                     out))
    (nreverse out)))

(defun prefixes (pane)
  (mapcar #'car
          (prefixed-lines (eikonal.editor.surface:document-surface-layout pane))))

(defun heading-blocks (document)
  "((LEVEL TEXT) ...)：顶层标题块的 level 和正文。"
  (loop for node in (eikonal.document:document-nodes document)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) :heading))
          collect (list (getf (eikonal.document:node-attributes node) :level)
                        (eikonal.document:node-plain-text node))))

(defun settle (pane)
  (eikonal.editor.surface:document-surface-invalidate-layout pane)
  (eikonal.editor.surface:document-surface-request-refresh pane)
  (sleep 0.05))

(defun seed (pane position)
  (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil)
  (eikonal.editor.surface:document-surface-invalidate-layout pane)
  (eikonal.editor.surface:document-surface-request-refresh pane)
  (sleep 0.05))

(defun press (pane direction)
  (eikonal.editor.surface:document-surface-move-caret pane direction))

(defun backspace (pane session)
  "和 COM-DOCUMENT-EDITOR-BACKSPACE 同一条路径：移动层给 range，会话层删文本；
  没有字符可删时，空标题块首退格删掉空标题块（结构分支）。"
  (let* ((document (eikonal.base:session-document session))
         (position (eikonal.editor.surface:document-surface-caret pane))
         (range (or (eikonal.editor.surface:document-surface-backspace-range
                     document position)
                    (and (fboundp
                          'eikonal.editor.surface::document-surface-backspace-block-range)
                         (eikonal.editor.surface::document-surface-backspace-block-range
                          document position)))))
    (when range
      (eikonal.base:session-edit session :delete-text :range range)
      (settle pane)
      t)))

(defun to-heading-end (pane start length)
  "从标题行文字开头按右走 LENGTH 步，落到标题正文末尾。"
  (seed pane start)
  (loop repeat length do (press pane :right)))

(defun delete-top-level-nodes (pane session start-index end-index)
  "删掉顶层 [START-INDEX, END-INDEX) 的节点（和选区删除/kill-region 同一条路径）。"
  (let* ((document (eikonal.base:session-document session))
         (range (eikonal.document:make-document-range
                 (eikonal.document:document-position-from-path
                  document (vector start-index) 0)
                 (eikonal.document:document-position-from-path
                  document (vector end-index) 0))))
    (eikonal.base:session-edit session :delete-text :range range)
    (settle pane)))

(defun probe-frame (session title)
  "打开 offscreen frame，等到 pane/session/layout 都就绪，返回 pane。"
  (let ((frame (eikonal.editor.surface:open-document-session
                session :title title)))
    (values frame
            (wait-until
             (lambda ()
               (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                 (and pane
                      (eikonal.editor.surface:document-surface-session pane)
                      (eikonal.editor.surface:document-surface-layout pane)))))
            (eikonal.editor.base::document-editor-editor-pane frame))))

(defun scenario-empty-heading ()
  "场景 1：删光标题文字，标题块仍然在（空标题），后面的小节级别不变。"
  (let* ((document (eikonal.file-io:make-tree-document
                    :nodes (list (heading "sec1" 1)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body one.")
                                 (eikonal.document:make-line-break)
                                 (heading "sub" 2)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body two."))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-heading-empty-mode)))
    (multiple-value-bind (frame ok pane) (probe-frame session "heading empty keep")
      (declare (ignore pane))
      (unwind-protect
           (progn
             (check "frame/session 就绪" ok)
             (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                    (layout (eikonal.editor.surface:document-surface-layout pane))
                    (lines-before (length (eikonal.typesetting:layout-content-lines
                                           layout)))
                    (first-line (first (prefixed-lines layout))))
               (check "初始编号：\"1 \" 和 \"1.1 \""
                      (equal (prefixes pane) '("1 " "1.1 "))
                      (format nil "~s" (prefixes pane)))
               (when first-line
                 (to-heading-end pane (cdr first-line) 4)
                 (loop for step from 1 to 4
                       do (backspace pane session)
                          (format t "~&@@@ 删第 ~d 个字后：headings=~s 编号=~s~%"
                                  step
                                  (heading-blocks
                                   (eikonal.base:session-document session))
                                   (prefixes pane))
                           (let* ((lines (eikonal.typesetting:layout-content-lines
                                          (eikonal.editor.surface:document-surface-layout pane)))
                                  (ln (first (coerce lines 'list)))
                                  (p (and ln (eikonal.typesetting:content-line-prefix ln)))
                                  (lb (and ln (eikonal.typesetting:content-line-line ln))))
                             (push (list step
                                         (and p (eikonal.typesetting:text-box-string p))
                                         (and lb (round (eikonal.typesetting:line-box-ascent lb)))
                                         (and lb (round (eikonal.typesetting:line-box-descent lb)))
                                         (and ln (round (eikonal.typesetting::content-line-y ln)))
                                         (length lines))
                                   *notes*))
                           (finish-output))
                 (check "删空最后一个字符后标题块仍然在（空标题，level 1）"
                        (equal (heading-blocks
                                (eikonal.base:session-document session))
                               '((1 "") (2 "sub")))
                        (format nil "headings=~s"
                                (heading-blocks
                                 (eikonal.base:session-document session))))
                 (check "空标题的编号仍然是 1，子标题仍是 1.1"
                        (equal (prefixes pane) '("1 " "1.1 "))
                        (format nil "~s" (prefixes pane)))
                 (let* ((caret (eikonal.document:document-position-path
                                (eikonal.editor.surface:document-surface-caret pane)))
                        (content (eikonal.typesetting:layout-content-lines
                                  (eikonal.editor.surface:document-surface-layout pane)))
                        (pbox (and (plusp (length content))
                                   (eikonal.typesetting:content-line-prefix
                                    (aref content 0))))
                        (lines (length content)))
                   (check "空标题的节号前缀盒带着标题文字样式（样式 NIL 就画不出来）"
                          (and pbox
                               (string= (eikonal.typesetting:text-box-string pbox) "1 ")
                               (not (null (eikonal.typesetting:text-box-style pbox))))
                          (format nil "prefix=~s style=~s"
                                  (and pbox (eikonal.typesetting:text-box-string pbox))
                                  (and pbox (eikonal.typesetting:text-box-style pbox))))
                   (multiple-value-bind (caret-x caret-y)
                       (eikonal.typesetting:layout-stop-geometry
                        (eikonal.editor.surface:document-surface-layout pane)
                        (eikonal.editor.surface:document-surface-caret pane))
                     (declare (ignore caret-y))
                     (let* ((line0 (and (plusp (length content)) (aref content 0)))
                            (prefix-right
                              (and line0 pbox
                                   (+ (eikonal.typesetting::content-line-x line0)
                                      (eikonal.typesetting:box-x pbox)
                                      (eikonal.typesetting:box-width pbox)))))
                       ;; 用户 2026-12-24：「删除最后一个字符 P，整个 sec1 标题都没有了……
                       ;; 似乎标题块还在，但是 1 已经看不见了，光标也到编辑区最前面」。
                       ;; 空标题那行唯一的盒是生成前缀「1 」：光标要停在前缀之后（文字本该
                       ;; 开始的位置），停在前缀上会盖住节号且没字符可重画。
                       (check "空标题的光标停在前缀之后，不压在节号「1」上"
                              (and prefix-right caret-x (>= caret-x prefix-right))
                              (format nil "caret-x=~s prefix-right=~s"
                                      caret-x prefix-right))))
                   (check "删空后光标还落在标题块里，没被挤到文档开头"
                          (and (>= (length caret) 2)
                               (zerop (aref caret 0))
                               (zerop (aref caret 1)))
                          (format nil "caret-path=~s" (coerce caret 'list)))
                   (check "删空后排版行数不减少（标题行还在版面上）"
                          (= lines lines-before)
                          (format nil "lines ~d → ~d" lines-before lines))))))
        (ignore-errors (eikonal.clim:frame-exit frame))))))

(defun scenario-promote-on-heading-delete ()
  "场景 2：删掉 sec1 标题行，1.1 小节自动上提成 sec（level 1），它的子节 1.1.1 成 1.2。"
  (let* ((document (eikonal.file-io:make-tree-document
                    :nodes (list (heading "sec1" 1)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body one.")
                                 (eikonal.document:make-line-break)
                                 (heading "sub" 2)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body two.")
                                 (eikonal.document:make-line-break)
                                 (heading "deep" 3)
                                 (eikonal.document:make-line-break)
                                 (heading "next-sec" 1)
                                 (eikonal.document:make-line-break)
                                 (heading "untouched" 2))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-heading-empty-mode)))
    (multiple-value-bind (frame ok pane) (probe-frame session "heading promote")
      (declare (ignore pane))
      (unwind-protect
           (progn
             (check "升级场景：frame/session 就绪" ok)
             (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
               (check "升级场景初始编号"
                      (equal (prefixes pane) '("1 " "1.1 " "1.1.1 " "2 " "2.1 "))
                      (format nil "~s" (prefixes pane)))
               ;; 顶层第 0 个节点就是 sec1 标题块，第 1 个是它后面的换行：只删标题块本身。
               (delete-top-level-nodes pane session 0 1)
               (format t "~&@@@ 删掉 sec1 标题行后：headings=~s 编号=~s~%"
                       (heading-blocks (eikonal.base:session-document session))
                       (prefixes pane))
               (finish-output)
               (check "sec1 删掉后 1.1 上提成 level 1（sec），它的子节跟着降一级"
                      (equal (heading-blocks (eikonal.base:session-document session))
                             '((1 "sub") (2 "deep") (1 "next-sec") (2 "untouched")))
                      (format nil "headings=~s"
                              (heading-blocks (eikonal.base:session-document session))))
               (check "上提后的编号：1 / 1.1 / 2 / 2.1"
                      (equal (prefixes pane) '("1 " "1.1 " "2 " "2.1 "))
                      (format nil "~s" (prefixes pane)))))
        (ignore-errors (eikonal.clim:frame-exit frame))))))

(defun scenario-backspace-on-empty-heading-delete ()
  "场景 3：空标题块首（光标在生成编号「1」后面）再按退格 = 删掉 sec 块，
  后面的 1.1 由 subsec 上提成 sec —— 用户 2026-12-24 的复现步骤。"
  (let* ((document (eikonal.file-io:make-tree-document
                    :nodes (list (heading "P" 1)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body one.")
                                 (eikonal.document:make-line-break)
                                 (heading "sub" 2)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body two.")
                                 (eikonal.document:make-line-break)
                                 (heading "deep" 3))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-heading-empty-mode)))
    (multiple-value-bind (frame ok pane) (probe-frame session "backspace empty heading")
      (declare (ignore pane))
      (unwind-protect
           (progn
             (check "块首退格场景：frame/session 就绪" ok)
             (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                    (document (eikonal.base:session-document session))
                    (first-line (first (prefixed-lines
                                        (eikonal.editor.surface:document-surface-layout
                                         pane)))))
               (check "块首退格前编号：1 / 1.1 / 1.1.1"
                      (equal (prefixes pane) '("1 " "1.1 " "1.1.1 "))
                      (format nil "~s" (prefixes pane)))
               (when first-line
                 (to-heading-end pane (cdr first-line) 1)
                 (backspace pane session)
                 (check "删掉最后一个字符后是空标题（块还在）"
                        (equal (heading-blocks document)
                               '((1 "") (2 "sub") (3 "deep")))
                        (format nil "~s" (heading-blocks document)))
                 (let ((deleted (backspace pane session)))
                   (check "空标题块首退格删掉了 sec 块" (and deleted t))
                   (check "1.1 从 subsec 上提成 sec，1.1.1 跟着上提"
                          (equal (heading-blocks document)
                                 '((1 "sub") (2 "deep")))
                          (format nil "~s" (heading-blocks document)))
                   (check "上提后的编号：1 / 1.1"
                          (equal (prefixes pane) '("1 " "1.1 "))
                          (format nil "~s" (prefixes pane)))
                   (check "标题块后面的空行一起删掉，文档不以空行开头"
                          (let ((first (eikonal.document:document-node-at
                                        document 0)))
                            (and (eq (eikonal.document:node-kind first) :text)
                                 (string= (eikonal.document:node-text first)
                                          "Body one.")))
                          (let ((first (eikonal.document:document-node-at
                                        document 0)))
                            (format nil "~s ~s" (eikonal.document:node-kind first)
                                    (ignore-errors
                                      (eikonal.document:node-text first)))))))))
        (ignore-errors (eikonal.clim:frame-exit frame))))))

(defun run ()
  (scenario-empty-heading)
  (scenario-promote-on-heading-delete)
  (scenario-backspace-on-empty-heading-delete))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (sb-debug:print-backtrace :count 18)))

(format t "~&@@@ 度量 ~s~%" (reverse *notes*))
(format t "~&@@@ 失败项：~s~%" (reverse *failed*))
(format t "~&@@@ HEADING-EMPTY-KEEP：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ HEADING-EMPTY-KEEP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ HEADING-EMPTY-KEEP-FAILED~%") (uiop:quit 1)))
