;;; 光标格的三个位置规则（手动探针，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-line-start.lisp
;;;
;; 规则（用户 2026-12-10 两次报：先「在每一行最右按右键会显示出行首字符」，再
;;「In absorption 行首宽度不匹配、位置有偏差、没有反白直接盖住；空格要按两次才到 a，a 也
;; 没有反白」）：
;;   行首 → 踩住第一个字（和行中间一样反白），行尾 → 方块（那里没有字可踩），
;;   相邻盒共享的边界 → 右边界是**前一个盒**没有字的尾巴，要还给右边那个字。
;; 这里在真实 document surface 上按内容行逐条钉住：行首、行中间、行尾三种位置都问，
;; 再问「每个空格之后那一格是不是踩住了下一个字」（词盒 + 空格盒的行最容易在这里出错）。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 5))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun caret-cell-char (pane)
  "光标格的 (values CHARACTER WIDTH)；落在行首/行尾/对象上时 CHARACTER 是 NIL。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (and document (eikonal.editor.surface:document-surface-caret pane)))
         (layout (and document (eikonal.editor.surface:document-surface-layout pane)))
         (affinity (eikonal.editor.surface:document-surface-caret-affinity pane)))
    (when (and caret layout)
      (multiple-value-bind (width character)
          (eikonal.editor.surface:document-surface-caret-cell
           layout
           (eikonal.document:document-position-index caret)
           (eikonal.document:document-position-offset caret)
           (and affinity :next)
           caret
           (eikonal.editor.surface:document-surface-caret-prefix pane))
        (values character width)))))

(defun goto (pane position)
  (eikonal.editor.surface:document-surface-goto-position pane position)
  (eikonal.editor.surface:document-surface-invalidate-layout pane)
  (eikonal.editor.surface:document-surface-refresh pane))

(defun line-end (layout index)
  (eikonal.typesetting:line-box-end-position
   (eikonal.typesetting:content-line-line
    (aref (eikonal.typesetting:layout-content-lines layout) index))))

(defun line-start (layout index)
  (eikonal.typesetting:line-box-start-position
   (eikonal.typesetting:content-line-line
    (aref (eikonal.typesetting:layout-content-lines layout) index))))

(defun after-position (position offset)
  "POSITION 所在节点、偏移加上 OFFSET 的那个缝隙。"
  (eikonal.document:make-document-position-path
   (eikonal.document:document-position-path position)
   (+ (eikonal.document:document-position-offset position) offset)))

(defun line-box-boundaries (line)
  "这一行里「前一个盒的 END 正好是后一个盒的 START」的边界，返回
(VALUES POSITION 右边那个字)。成行把文字切成「词 + 空格」多个盒，边界就落在空格之后。
"
  (let ((boundaries '())
        (boxes (eikonal.typesetting:content-line-boxes line)))
    (loop for (left right) on boxes
          while right
          when (and (eikonal.typesetting:text-box-p left)
                    (eikonal.typesetting:text-box-p right)
                    (eikonal.typesetting:text-box-document-p left)
                    (eikonal.typesetting:text-box-document-p right)
                    (= (eikonal.typesetting:text-box-end left)
                       (eikonal.typesetting:text-box-start right))
                    (equalp (eikonal.typesetting:text-box-path left)
                            (eikonal.typesetting:text-box-path right))
                    (plusp (length (eikonal.typesetting:text-box-string right))))
            do (push (list (eikonal.document:make-document-position-path
                            (eikonal.typesetting:text-box-path right)
                            (eikonal.typesetting:text-box-start right))
                           (char (eikonal.typesetting:text-box-string right) 0))
                     boundaries))
    (nreverse boundaries)))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string
                  (format nil "alpha beta~%gamma delta~%zeta eta theta~%")))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session session :title "caret cell")))
    (unwind-protect
         (progn
           (check "surface 就绪"
                  (wait-until (lambda ()
                                (and (eikonal.editor.base::document-editor-editor-pane frame)
                                     (eikonal.editor.surface:document-surface-layout
                                      (eikonal.editor.base::document-editor-editor-pane frame))))))
           (let ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                 (starts '())
                 (ends '())
                 (middles '()))
             (dotimes (i 3)
               (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
                      (start (line-start layout i))
                      (end (line-end layout i)))
                 (goto pane start)
                 (multiple-value-bind (character width) (caret-cell-char pane)
                   (push (list i character width) starts)
                   (check (format nil "行~a 行首踩住第一个字" i)
                          (and character (plusp (or width 0)))
                          (format nil "char=~s width=~s" character width)))
                 (goto pane (after-position start 1))
                 (multiple-value-bind (character width) (caret-cell-char pane)
                   (push (list i character width) middles)
                   (check (format nil "行~a 行中间踩住右边的字" i)
                          (and character (plusp (or width 0)))
                          (format nil "char=~s width=~s" character width)))
                 (goto pane end)
                 (multiple-value-bind (character width) (caret-cell-char pane)
                   (push (list i character width) ends)
                   (check (format nil "行~a 行尾给方块" i) (null character)
                          (format nil "char=~s width=~s" character width)))
                 ;; 盒边界（空格之后那一格）必须踩住右边那个字：边界按两端都算归前一个盒，
                 ;; 前一个盒 END 之后没有字，掉回方块就是用户看到的「空格要按两次才到 a，
                 ;; a 也没有反白」。
                 (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
                        (boundaries (line-box-boundaries
                                     (aref (eikonal.typesetting:layout-content-lines layout) i)))
                        (wrong '()))
                   (dolist (boundary boundaries)
                     (goto pane (first boundary))
                     (multiple-value-bind (character width) (caret-cell-char pane)
                       (unless (and character (char= character (second boundary))
                                    (plusp (or width 0)))
                         (push (list (eikonal.document:document-position-offset
                                      (first boundary))
                                     (second boundary) character width)
                               wrong))))
                   (check (format nil "行~a 盒边界踩住右边的字" i)
                          (null wrong)
                          (format nil "边界数=~d 错的=~s" (length boundaries)
                                  (nreverse wrong))))))
             (format t "~&--- 行首=~s~%--- 中间=~s~%--- 行尾=~s~%" (nreverse starts)
                     (nreverse middles) (nreverse ends))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

(probe)

(format t "~&@@@ 光标格位置规则探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
