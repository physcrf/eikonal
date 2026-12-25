;;; check-list-item-end-caret.lisp --- 列表项行尾（块尾空白后）的光标 x 不能落回正文里。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-list-item-end-caret.lisp
;;;
;;; 用户 2026-12-25：「现在的位置，光标直接盖住字母 r 和 .，并且没有反白」。
;;; 块尾空白（`LINE-BOX-TRAILING`）排在最后一个正文盒**之后**，但 `%LINE-TRAILING-STOP-X`
;;; 以 `(BOX-WIDTH LINE-BOX)`（宽度之和）为基准；带项目符号缩进的行，正文盒的 X 抬了
;;; 缩进量而宽度里没有它，于是行尾光标的 x 比正文右缘还左，块盖住末尾几个字。
;;; 契约：列表项块尾的光标 x 必须 > 行尾正文字符前的光标 x，且不落在最后一个正文盒里。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t)
      (ql:quickload "eikonal.eikon.generic" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(handler-case
    (progn

(eikonal.base:define-mode probe-list-item-end-caret-mode
    (:description "Probe list item end caret" :lighter "PLIC"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-list-item-end-caret-mode))
  '(:text.edit :selection :copy :block.heading.numbered :block.table))
(defmethod eikonal.eikon:eikon-document-style-name ((document eikonal.file-io:tree-document))
  (declare (ignore document))
  "generic")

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

(defun line-texts (line)
  (format nil "~{~a~^|~}"
          (loop for b in (eikonal.typesetting:content-line-boxes line)
                when (typep b 'eikonal.typesetting:text-box)
                  collect (eikonal.typesetting:text-box-string b))))

(defun layout-lines (layout)
  "版面内容行；再等一下它可能还没铺完。"
  (let ((lines '()))
    (dotimes (i 200)
      (setf lines (coerce (eikonal.typesetting:layout-content-lines layout) 'list))
      (when (find-if (lambda (l) (plusp (length (line-texts l)))) lines)
        (return))
      (sleep 0.01))
    lines))

(defun line-of (lines needle)
  "含 NEEDLE 文字的版面行。"
  (or (find-if (lambda (l) (search needle (line-texts l))) lines)
      (find-if (lambda (l) (search needle (string-downcase (line-texts l))))
               lines)))

(defun caret-x (pane position)
  (eikonal.editor.surface:document-surface-apply-caret pane position)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (multiple-value-bind (x) (eikonal.editor.surface::document-surface-caret-metrics pane)
    x))

(handler-case
    (let* ((item (eikonal.document:make-block
                  :list-item
                  (list (eikonal.document:make-text-run "A.")
                        (eikonal.document:make-text-run " b. "))))
           (para (eikonal.document:make-block
                  :paragraph
                  (list (eikonal.document:make-text-run "C. "))))
           (document (eikonal.eikon:make-eikon-document
                      :style (eikonal.eikon:find-eikon-style "generic")
                      :nodes (list item para)))
           (session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-list-item-end-caret-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "list item end caret")))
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
                    (all-lines (layout-lines layout))
                    (item-line (line-of all-lines "b."))
                    (para-line (line-of all-lines "C.")))
               (check "版面上找到列表项行与普通段落行"
                      (and item-line para-line)
                      (format nil "lines=~{~s~^ / ~}" (mapcar #'line-texts all-lines)))
               (when (and item-line para-line)
                 (let* ((item-box (eikonal.typesetting:content-line-line item-line))
                        (item-boxes (eikonal.typesetting:content-line-boxes item-line))
                        (last-item (car (last item-boxes)))
                        (item-line-x (eikonal.typesetting:content-line-x item-line))
                        (item-right (+ item-line-x
                                       (eikonal.typesetting:box-x last-item)
                                       (eikonal.typesetting:box-width last-item)))
                        ;; 行尾空白盒（被裁出来的 " "）确实存在，否则这一行没有块尾空白可以测。
                        (trailing (eikonal.typesetting:line-box-trailing item-box))
                        (item-end-text (eikonal.document:make-document-position-path
                                        #(0 1) (1- (length " b. "))))
                        (item-end-block (eikonal.document:make-document-position-path #(0 2) 0))
                        (para-end-text (eikonal.document:make-document-position-path
                                        #(1 0) (1- (length "C. "))))
                        (para-end-block (eikonal.document:make-document-position-path #(1 1) 0))
                        (x-item-text (caret-x pane item-end-text))
                        (x-item-block (caret-x pane item-end-block))
                        (x-para-text (caret-x pane para-end-text))
                        (x-para-block (caret-x pane para-end-block))
                        (_ (ignore-errors
                             (eikonal.editor.surface:document-surface-refresh pane))))
                   (declare (ignore _))
                   (check "列表项行尾有被裁掉的行尾空白盒"
                          (not (null trailing))
                          (format nil "trailing=~s" trailing))
                   (check "列表项：块尾光标在行尾正文字符右侧"
                          (and (numberp x-item-text) (numberp x-item-block)
                               (> x-item-block x-item-text))
                          (format nil "text-x=~,2f block-x=~,2f" x-item-text x-item-block))
                   (check "列表项：块尾光标不落在最后一个正文盒里"
                          (and (numberp x-item-block)
                               (>= x-item-block item-right))
                          (format nil "block-x=~,2f 正文右缘=~,2f (line-x=~,2f box-x=~,2f)"
                                  x-item-block item-right item-line-x
                                  (eikonal.typesetting:box-x last-item)))
                   (check "普通段落：块尾光标在行尾正文字符右侧（不受缩进影响）"
                          (and (numberp x-para-text) (numberp x-para-block)
                               (> x-para-block x-para-text))
                          (format nil "text-x=~,2f block-x=~,2f" x-para-text x-para-block))))))
        (ignore-errors (eikonal.clim:frame-exit frame))
        (sleep 0.2)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ LIST-ITEM-END-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ LIST-ITEM-END-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LIST-ITEM-END-CARET-FAILED~%") (uiop:quit 1)))
  (error (e)
    (format t "~&@@@ ERROR-OUTER: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1))))
