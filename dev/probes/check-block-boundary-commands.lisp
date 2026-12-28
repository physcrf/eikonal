;;; check-block-boundary-commands.lisp --- 段落块边界的真实退格/Delete 命令。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-block-boundary-commands.lisp
;;;
;;; 模型层的合并入口见 check-cross-block-delete；这里是命令层：
;;;   * 第二段开头按 Backspace 把两段合成一段；
;;;   * 第一段末尾按 Delete 把两段合成一段；
;;;   * 标题/段落这类不可合并的边界，退格仍只是左移，不吞字符。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(eikonal.base:define-mode probe-block-boundary-command-mode
    (:description "Probe block boundary commands" :lighter "BBC"))

(defmethod eikonal.base:mode-document-capabilities
    ((mode probe-block-boundary-command-mode))
  '(:text.edit :selection :copy :block.edit :block.heading
    :block.heading.numbered :block.list))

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

(defun para (string)
  (eikonal.document:make-block
   :paragraph (list (eikonal.document:make-text-run string))))

(defun heading (string)
  (eikonal.document:make-block
   :heading (list (eikonal.document:make-text-run string))
   :attributes '(:level 1)))

(defun pos (path offset)
  (eikonal.document:make-document-position-path
   (coerce path 'vector) offset))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun caret-kind-path (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (and caret
         (coerce (eikonal.document:document-position-path caret) 'list))))

(defun run-command (nodes command position)
  (let* ((document (eikonal.document:make-simple-document :nodes nodes))
         (session (eikonal.base:make-document-session
                   document :backend :tree
                   :mode (eikonal.base:find-mode
                          'probe-block-boundary-command-mode)))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "block boundary command probe")))
    (unwind-protect
         (let ((pane (wait-until
                      (lambda ()
                        (let ((pane (eikonal.editor.base::document-editor-editor-pane
                                     frame)))
                          (and pane
                               (eikonal.editor.surface:document-surface-layout pane)
                               pane))))))
           (if (null pane)
               (values nil document)
               (progn
                 (eikonal.editor.surface:document-surface-set-caret pane position)
                 (eikonal.clim:execute-frame-command frame (list command))
                 (sleep 0.2)
                 (values pane document))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

(multiple-value-bind (pane document)
    (run-command (list (para "alpha") (para "beta"))
                 'eikonal.editor.surface::com-document-editor-backspace
                 (pos #(1 0) 0))
  (declare (ignore pane))
  (check "第二段开头退格：两段合并"
         (and (string= "alphabeta" (plain document))
              (= 1 (eikonal.document:document-node-count document)))
         (format nil "text=~s nodes=~d"
                 (plain document)
                 (eikonal.document:document-node-count document))))

(multiple-value-bind (pane document)
    (run-command (list (para "alpha") (para "beta"))
                 'eikonal.editor.surface::com-document-editor-delete
                 (pos #(0 1) 0))
  (declare (ignore pane))
  (check "第一段末尾 Delete：两段合并"
         (and (string= "alphabeta" (plain document))
              (= 1 (eikonal.document:document-node-count document)))
         (format nil "text=~s nodes=~d"
                 (plain document)
                 (eikonal.document:document-node-count document))))

(multiple-value-bind (pane document)
    (run-command (list (heading "H") (para "body"))
                 'eikonal.editor.surface::com-document-editor-backspace
                 (pos #(1 0) 0))
  (check "标题与段落边界退格不删除字符"
         (and (string= "Hbody" (plain document))
              (= 2 (eikonal.document:document-node-count document)))
         (format nil "text=~s nodes=~d"
                 (plain document)
                 (eikonal.document:document-node-count document)))
  (check "不可合并边界退格后光标左移到标题末尾"
         (and pane (equal (caret-kind-path pane) '(0 1)))
         (format nil "caret-path=~s" (and pane (caret-kind-path pane)))))

(format t "~&@@@ 块边界命令：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[BLOCK-BOUNDARY-COMMANDS-FAILED~;BLOCK-BOUNDARY-COMMANDS-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
