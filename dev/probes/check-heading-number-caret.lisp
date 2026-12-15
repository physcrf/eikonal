;;; check-heading-number-caret.lisp --- 章节编号（行首生成前缀）只有一个停靠位。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-heading-number-caret.lisp
;;;
;;; 用户 2026-12-15：当光标在章节编号右边按左，光标不动，但其实已经往左走了。按两下左，
;;; 需要按两下右才能回来，再继续按右才会往右走。
;;;
;;; 原因：行首生成前缀（节号、列表圆点）以前按**字符位**逐个停（"1 " 有 stop 0 和 stop 1）。
;;; 从文字开头按左先落在空格那一格（x=前缀宽-6，和文字开头只差几像素，看着像没动），
;;; 再按一次左才到编号左缘；回来要按两次右，再按右才真的往右走。
;;;
;;; 契约：前缀只有一个停靠位（下标 0 = 编号左缘，表示光标在编号外面）。
;;;   * 从标题文字开头按一次左 → 停在前缀停靠位 0（编号左缘），光标 x 明显左移；
;;;   * 在停靠位再按一次左 → 离开前缀，回到上一段末尾（普通字符移动）；
;;;   * 在停靠位按一次右 → 回到标题文字开头（不是 1，不是要按两次）；
;;;   * 从标题文字开头按右 → 走到下一个字符。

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

(eikonal.base:define-mode probe-heading-number-mode
    (:description "Probe heading number caret" :lighter "PHN"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-heading-number-mode))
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

(defun same-p (a b)
  (and (equalp (getf a :path) (getf b :path))
       (= (getf a :offset) (getf b :offset))))

(defun seed (pane position)
  (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (eikonal.editor.surface:document-surface-move-caret pane direction)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(handler-case
    (let* ((document (eikonal.file-io:make-tree-document
               :nodes (list (eikonal.document:make-text-run "Before.")
                            (eikonal.document:make-line-break)
                            (eikonal.document:make-line-break)
                            (eikonal.document:make-block
                             :heading
                             (list (eikonal.document:make-text-run "The Model"))
                             :attributes (list :level 1))
                            (eikonal.document:make-line-break)
                            (eikonal.document:make-line-break)
                            (eikonal.document:make-text-run "After."))))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-heading-number-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "heading number caret")))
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
                (lines (eikonal.typesetting:layout-content-lines layout))
                (line (loop for l across lines
                            when (eikonal.typesetting:content-line-prefix l)
                              return l))
                (box (and line (eikonal.typesetting:content-line-line line)))
                (prefix (and line (eikonal.typesetting:content-line-prefix line)))
                (start (and box (eikonal.typesetting:line-box-start-position box))))
           (check "标题行有生成前缀（节号）" (not (null prefix))
                  (format nil "prefix=~s lines=~d"
                          (and prefix (eikonal.typesetting:text-box-string prefix))
                          (length lines)))
           (when start
             (let ((at-text (seed pane start)))
               (check "标题文字开头：不在前缀停靠位里"
                      (and (null (getf at-text :prefix)) (numberp (getf at-text :x)))
                      (brief at-text))
               ;; 一次左 → 前缀停靠位 0（编号左缘），x 明显左移
               (let ((in-prefix (press pane :left)))
                 (check "按一次左 → 停在前缀停靠位 0（编号左缘）"
                        (eql 0 (getf in-prefix :prefix))
                        (brief in-prefix))
                 (check "停在编号左缘时 x 确实左移（不是只差几像素的空格格）"
                        (and (numberp (getf in-prefix :x)) (numberp (getf at-text :x))
                             (<= (getf in-prefix :x) (- (getf at-text :x) 8)))
                        (format nil "prefix-x=~,2f text-x=~,2f"
                                (getf in-prefix :x) (getf at-text :x)))
                 ;; 一次右 → 回到标题文字开头（不是要按两次）
                 (let ((back (press pane :right)))
                   (check "在前缀停靠位按一次右 → 回到标题文字开头"
                          (and (null (getf back :prefix)) (same-p back at-text))
                          (brief back)))
                 ;; 再按右 → 走到下一个字符
                 (let ((next (press pane :right)))
                   (check "回到文字开头后按右 → 真的往右走（下一个字符）"
                          (and (null (getf next :prefix))
                               (> (getf next :x) (getf at-text :x)))
                          (brief next)))
                 ;; 前缀停靠位按左 → 离开前缀，回到标题之前（普通字符移动）
                 (seed pane start)
                 (press pane :left)
                 (let ((prev (press pane :left)))
                   (check "在前缀停靠位再按一次左 → 离开前缀，回到标题之前"
                          (and (null (getf prev :prefix))
                               (let ((path (getf prev :path)))
                                 (and path (vectorp path)
                                      (integerp (aref path 0))
                                      (< (aref path 0) 3))))
                          (brief prev)))))))
         (ignore-errors (eikonal.clim:frame-exit frame)))
    (sleep 0.2)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ HEADING-NUMBER-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ HEADING-NUMBER-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ HEADING-NUMBER-CARET-FAILED~%") (uiop:quit 1)))
