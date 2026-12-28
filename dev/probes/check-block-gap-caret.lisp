;;; check-block-gap-caret.lisp --- 块边界缝隙的光标身份：行尾不折进下一个块。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-block-gap-caret.lisp
;;;
;;; 排版层把「块前面的顶层缝隙」当作上一行行尾（例如正文紧接标题块、中间没有
;;; :LINE-BREAK 的页面树）。以前 DOCUMENT-SURFACE-SET-CARET 无条件把块路径折成
;;; 块内第一个叶子，于是：
;;;
;;;   * 删除后停在块边界（行尾）的光标按 End/C-e 会跳进下一块；
;;;   * 同一行尾，导航/点击与编辑后的光标表现不同。
;;;
;;; 契约：
;;;   * 块边界在上一行时，SET-CARET 保留该边界（行尾）；
;;;   * 块紧接着 :LINE-BREAK 时，块路径仍折进块内第一行（块首）；
;;;   * 行尾按 C-e 不换行、不跳进下一块。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(eikonal.base:define-mode probe-block-gap-caret-mode
    (:description "Probe block gap caret" :lighter "BGC"))

(defmethod eikonal.base:mode-document-capabilities
    ((mode probe-block-gap-caret-mode))
  '(:text.edit :selection :copy :block.edit :block.heading
    :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun text (string) (eikonal.document:make-text-run string))

(defun heading (string)
  (eikonal.document:make-block
   :heading (list (text string)) :attributes '(:level 1)))

(defun pos (path offset)
  (eikonal.document:make-document-position-path
   (coerce path 'vector) offset))

(defun caret-path (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (and caret
         (list (coerce (eikonal.document:document-position-path caret) 'list)
               (eikonal.document:document-position-offset caret)))))

(defun mode ()
  (eikonal.base:find-mode 'probe-block-gap-caret-mode))

(defun run ()
  ;; 正文紧接标题块：中间没有 :LINE-BREAK，块前缝隙就是上一行行尾。
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes (list (text "abc")
                         (heading "H")
                         (text "def"))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode (mode)))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "block gap caret probe")))
    (unwind-protect
         (let ((pane (wait-until
                      (lambda ()
                        (let ((pane (eikonal.editor.base::document-editor-editor-pane
                                     frame)))
                          (and pane
                               (eikonal.editor.surface:document-surface-layout pane)
                               pane))))))
           (check "frame/layout 就绪" (not (null pane)))
           (when pane
             ;; SESSION-SET-CARET 是标签页/链接/标题跳转的入口；它也要让窗格的呈现
             ;; 状态（软换行侧、goal、前缀）失效，即使调用方没有窗格参数。
             (setf (eikonal.editor.surface:document-surface-caret-affinity pane) :next
                   (eikonal.editor.surface:document-surface-caret-goal pane)
                   (cons (eikonal.editor.surface:document-surface-caret pane) 100)
                   (eikonal.editor.surface:document-surface-caret-prefix pane) 0)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.base:session-set-caret session (pos #(0) 0)))
             (check "SESSION-SET-CARET 清掉窗格呈现状态"
                    (and (null (eikonal.editor.surface:document-surface-caret-affinity pane))
                         (null (eikonal.editor.surface:document-surface-caret-goal pane))
                         (null (eikonal.editor.surface:document-surface-caret-prefix pane)))
                    (format nil "affinity=~s goal=~s prefix=~s"
                            (eikonal.editor.surface:document-surface-caret-affinity pane)
                            (eikonal.editor.surface:document-surface-caret-goal pane)
                            (eikonal.editor.surface:document-surface-caret-prefix pane)))
             (check "程序化块起点目标折到块内第一叶"
                    (equalp #(1 0)
                            (eikonal.document:document-position-path
                             (eikonal.base:document-block-start-position
                              document (pos #(1) 0))))
                    (format nil "target=~s"
                            (eikonal.base:document-block-start-position
                             document (pos #(1) 0))))
             (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
                    (line0 (aref (eikonal.typesetting:layout-content-lines layout) 0))
                    (line0-end (eikonal.typesetting:line-box-end-position
                                (eikonal.typesetting:content-line-line line0))))
               (check "第 0 行行尾是块前缝隙 #(1)"
                      (and (equalp #(1) (eikonal.document:document-position-path
                                         line0-end))
                           (zerop (eikonal.document:document-position-offset
                                   line0-end)))
                      (format nil "line0-end=~s" line0-end))
               ;; 把文字末端写成 run-end 拼法，SET-CARET 应保留行尾块缝隙。
               (eikonal.editor.surface:document-surface-set-caret
                pane (pos #(0) 3))
               (check "文字末尾写入后仍是块前行尾缝隙"
                      (equal (caret-path pane) '((1) 0))
                      (format nil "caret=~s" (caret-path pane)))
               (eikonal.editor.surface:document-surface-line-edge pane :end)
               (check "行尾按 C-e 不跳进下一个标题块"
                      (equal (caret-path pane) '((1) 0))
                      (format nil "caret=~s" (caret-path pane)))
               ;; 模拟 SESSION-EDIT 删除后直接把光标留在块边界上的状态。
               (eikonal.base::%session-note-caret session (pos #(1) 0))
               (eikonal.editor.surface:document-surface-invalidate-layout pane)
               (eikonal.editor.surface:document-surface-line-edge pane :end)
               (check "编辑留下的块边界光标按 C-e 仍留在行尾"
                      (equal (caret-path pane) '((1) 0))
                      (format nil "caret=~s" (caret-path pane))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

;; 块前面有显式 LINE-BREAK 时，块路径仍是块首，必须折进块内第一行。
(defun run-line-break-case ()
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes (list (text "abc")
                         (eikonal.document:make-line-break)
                         (heading "H"))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode (mode)))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "block gap after line break probe")))
    (unwind-protect
         (let ((pane (wait-until
                      (lambda ()
                        (let ((pane (eikonal.editor.base::document-editor-editor-pane
                                     frame)))
                          (and pane
                               (eikonal.editor.surface:document-surface-layout pane)
                               pane))))))
           (when pane
             (eikonal.editor.surface:document-surface-set-caret pane (pos #(2) 0))
             (check "LINE-BREAK 后的块路径折进块内第一行"
                    (equal (caret-path pane) '((2 0) 0))
                    (format nil "caret=~s" (caret-path pane)))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

(handler-case
    (progn (run) (run-line-break-case))
  (error (condition)
    (incf *failures*)
    (format t "~&@@@ 探针抛错：~a~%"
            (substitute #\Space #\Newline (princ-to-string condition)))))

(format t "~&@@@ 块边界光标：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[BLOCK-GAP-CARET-FAILED~;BLOCK-GAP-CARET-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
