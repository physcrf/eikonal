;;; check-line-start-prefix.lisp --- C-a 停在行首生成前缀（章节编号）最左的字符上。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-line-start-prefix.lisp
;;;
;;; 用户 2026-12-25：「在章节名那一行按 C-A，光标应该移动到章节编号前面。简单来说，所有
;;; 只读不可写对象在光标移动上应该和其他对象没有分别。唯一区别就是没有编辑命令」。
;;;
;;; 契约：
;;;   * 章节标题行按 C-a：光标停在编号最左那个可见字符的停靠位上（caret-prefix = 0），
;;;     其 x 比文字开头小（编号在文字左边）。
;;;   * 已经在前缀最左停靠位再按 C-a：原地不动。
;;;   * 前缀里按 C-e：离开前缀，停在行尾（编号只读，但不能把光标粘在里面）。
;;;   * 没有前缀的普通段落：C-a 与原来一样落在行首（caret-prefix 为 NIL）。
;;;   * 多级编号 "1.1 "：C-a 停在最左的 1，而不是小数点或最右的 1。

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

(eikonal.base:define-mode probe-line-start-prefix-mode
    (:description "Probe C-a on generated prefix" :lighter "PLSP"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-line-start-prefix-mode))
  '(:text.edit :selection :copy :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :path (and caret (eikonal.document:document-position-path caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :prefix (eikonal.editor.surface:document-surface-caret-prefix pane)
            :x x))))

(defun brief (caret)
  (format nil "path=~s off=~s prefix=~s x=~,2f"
          (getf caret :path) (getf caret :offset) (getf caret :prefix)
          (or (getf caret :x) -1)))

(defun seed (pane position &optional prefix)
  (eikonal.editor.surface:document-surface-apply-caret pane position :prefix prefix)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(defun line-start (pane)
  (eikonal.editor.surface::document-surface-line-edge pane :start)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(defun line-end (pane)
  (eikonal.editor.surface::document-surface-line-edge pane :end)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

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

(handler-case
    (let* ((document (eikonal.file-io:make-tree-document
               :nodes (list (eikonal.document:make-text-run "Before.")
                            (eikonal.document:make-line-break)
                            (heading "First" 1)
                            (eikonal.document:make-line-break)
                            (heading "Sub" 2)
                            (eikonal.document:make-line-break)
                            (eikonal.document:make-text-run "After."))))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-line-start-prefix-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "line start prefix")))
  (unwind-protect
       (progn
         (check "frame/session 就绪"
                (wait-until (lambda ()
                              (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                                (and pane
                                     (eikonal.editor.surface:document-surface-session pane)
                                     (eikonal.editor.surface:document-surface-layout pane))))))
         (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                (layout (eikonal.editor.surface:document-surface-layout pane))
                (lines (prefixed-lines layout))
                (one (first lines))
                (multi (second lines)))
           (check "两行标题带生成前缀：\"1 \" 与 \"1.1 \""
                  (and (= (length lines) 2)
                       (equal (car one) "1 ")
                       (equal (car multi) "1.1 "))
                  (format nil "~s" (mapcar #'car lines)))
           ;; 正文段落（无前缀）：C-a 与以前一样落在行首，不进前缀。
           (when one
             (let* ((pane-start (seed pane (cdr one)))
                    (at-text (line-start pane)))
               (check "章节 1 按 C-a：光标停到编号最左字符（caret-prefix = 0）"
                      (eql 0 (getf at-text :prefix))
                      (brief at-text))
               (check "C-a 在编号上，x 比文字开头左（编号画在文字左边）"
                      (and (numberp (getf at-text :x)) (numberp (getf pane-start :x))
                           (< (getf at-text :x) (getf pane-start :x)))
                      (format nil "prefix-x=~,2f text-x=~,2f"
                              (getf at-text :x) (getf pane-start :x)))
               (let ((again (line-start pane)))
                 (check "已在前缀最左停靠位再按 C-a：原地不动"
                        (and (eql 0 (getf again :prefix))
                             (eql (getf again :x) (getf at-text :x))
                             (equalp (getf again :path) (getf at-text :path)))
                        (brief again)))
               (let ((end (line-end pane)))
                 (check "前缀里按 C-e：离开前缀停在行尾"
                        (and (null (getf end :prefix))
                             (numberp (getf end :x))
                             (< (getf at-text :x) (getf end :x)))
                        (brief end)))))
           ;; 多级编号：C-a 落到最左的 1，而不是点或最右的 1。
           (when multi
             (let* ((start (cdr multi))
                    (text (seed pane (cdr multi)))
                    (leftmost (line-start pane)))
               (check "子章节 1.1 按 C-a：停在停靠位 0（最左的 1）"
                      (eql 0 (getf leftmost :prefix))
                      (brief leftmost))
               (check "最左停靠位的 x 比文字开头更左（跨过整段编号）"
                      (and (numberp (getf leftmost :x)) (numberp (getf text :x))
                           (< (getf leftmost :x) (getf text :x)))
                      (format nil "prefix-x=~,2f text-x=~,2f"
                              (getf leftmost :x) (getf text :x)))
               ;; 停在最左的 1 上按右：一位一位经过编号（不是一下跳回文字开头）。
               (let ((next (progn
                             (eikonal.editor.surface:document-surface-move-caret pane :right)
                             (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
                             (probe-caret pane))))
                 (check "前缀最左停靠位按右：走到下一个编号字符（1 → .）"
                        (and (eql 1 (getf next :prefix))
                             (numberp (getf next :x))
                             (< (getf leftmost :x) (getf next :x)))
                        (brief next))
                 (ignore-errors (eikonal.editor.surface:document-surface-refresh pane)))
               (let ((back (line-start pane)))
                 (check "从编号中间再按 C-a：回到最左停靠位 0"
                        (and (eql 0 (getf back :prefix))
                             (eql (getf back :x) (getf leftmost :x))
                             (equalp (getf back :path) (getf leftmost :path)))
                        (brief back)))
               (let ((end (line-end pane)))
                 (check "子章节前缀里按 C-e：离开前缀停在行尾"
                        (and (null (getf end :prefix))
                             (numberp (getf end :x)))
                        (brief end)))
               (ignore-errors (eikonal.editor.surface:document-surface-refresh pane)))))
    (ignore-errors (eikonal.clim:frame-exit frame)))
    (sleep 0.2)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ LINE-START-PREFIX：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ LINE-START-PREFIX-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LINE-START-PREFIX-FAILED~%") (uiop:quit 1)))
