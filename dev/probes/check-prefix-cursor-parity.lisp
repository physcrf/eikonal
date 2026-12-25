;;; check-prefix-cursor-parity.lisp --- 只读生成前缀的光标一致性：上下、鼠标、选区、题注编号。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-prefix-cursor-parity.lisp
;;;
;;; 用户 2026-12-25：「所有只读不可写对象在光标移动上应该和其他对象没有分别。唯一区别
;;; 就是没有编辑命令」；图表题注编号和章节编号同等待遇。契约：
;;;   * 上下方向键：目标列落在目标行的生成前缀区间里 → 停在前缀的字符停靠位上。
;;;   * 鼠标点在前缀字符上 → 光标落在那个前缀字符的停靠位上。
;;;   * Shift+左（选区扩展路径）从文字开头进前缀 → 盖住最后一个编号字符。
;;;   * 图表题注编号走同一套 content-line-prefix：C-a 停在编号最左字符，且不可编辑。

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

(eikonal.base:define-mode probe-prefix-cursor-parity-mode
    (:description "Probe prefix cursor parity" :lighter "PPCP"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-prefix-cursor-parity-mode))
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

(defun press (pane direction)
  (eikonal.editor.surface:document-surface-move-caret pane direction)
  (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
  (probe-caret pane))

(defun heading (title level)
  (eikonal.document:make-block
   :heading
   (list (eikonal.document:make-text-run title))
   :attributes (list :level level)))

(defun caption-text (string)
  (eikonal.document:make-text-run string))

(defun cell (string)
  (eikonal.document:make-block :table-cell (list (caption-text string))))

(defun table-node ()
  (eikonal.document:make-block
   :table
   (list (eikonal.document:make-block
          :caption (list (caption-text "Tab caption")))
         (eikonal.document:make-block
          :table-row (list (cell "A") (cell "B"))))
   :attributes '(:label "tab/one")))

(defun prefixed-lines (layout)
  "((PREFIX-STRING . CONTENT-LINE) ...)，按版面顺序。"
  (let ((out nil))
    (loop for line across (eikonal.typesetting:layout-content-lines layout)
          for prefix = (eikonal.typesetting:content-line-prefix line)
          when prefix
            do (push (cons (eikonal.typesetting:text-box-string prefix) line) out))
    (nreverse out)))

(defun layout-map (layout)
  (format nil "~{~a~^ | ~}"
          (loop for line across (eikonal.typesetting:layout-content-lines layout)
                for box = (eikonal.typesetting:content-line-line line)
                for p = (eikonal.typesetting:content-line-prefix line)
                collect (format nil "~a@~s"
                                (if p (eikonal.typesetting:text-box-string p) "-")
                                (eikonal.document:document-position-path
                                 (eikonal.typesetting:line-box-start-position box))))))

(defun click-prefix (pane line index)
  "在 LINE 的前缀第 INDEX 个字符上点一下鼠标；返回点完的光标状态。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (session (eikonal.editor.surface:document-surface-session pane))
         (box (eikonal.typesetting:content-line-line (cdr line)))
         (position (eikonal.typesetting:line-box-start-position box))
         (scroll (eikonal.base:view-state-scroll
                  (eikonal.base:session-view-state session))))
    (multiple-value-bind (lx ly)
        (eikonal.typesetting:layout-stop-geometry
         layout (list :prefix position index) nil)
      (let ((px (eikonal.editor.surface::document-surface-layout-x->pane-x (+ lx 2) pane))
            (py (eikonal.editor.surface::document-surface-content-y->pane-y (+ ly 6) scroll pane)))
        (eikonal.editor.surface:document-surface-click pane px py)
        (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
        (probe-caret pane)))))

(defun pos= (a b)
  (and a b
       (equalp (getf a :path) (getf b :path))
       (eql (getf a :offset) (getf b :offset))))

(handler-case
    (let* ((document (eikonal.eikon:make-eikon-document
               :style (eikonal.eikon:find-eikon-style "generic")
               :nodes (list (eikonal.document:make-text-run "Before.")
                            (heading "First" 1)
                            (heading "Sub" 2)
                            (eikonal.document:make-text-run "After.")
                            (table-node))))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-prefix-cursor-parity-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "prefix cursor parity")))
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
                (multi (second lines))
                (cap (third lines)))
           (check "三行带生成前缀：\"1 \"、\"1.1 \" 与图表题注编号"
                  (and (= (length lines) 3)
                       (equal (car one) "1 ")
                       (equal (car multi) "1.1 ")
                       (stringp (car cap))
                       (plusp (length (car cap))))
                  (format nil "~s" (mapcar #'car lines)))
           ;; ---- 上下方向键进前缀 ----
           (when (and one multi)
             (let* ((top (seed pane (eikonal.document:make-document-position 0 0)))
                    (down1 (press pane :down)))
               (check "从上一行按向下：落进章节 1 的前缀停靠位（caret-prefix = 0）"
                      (eql 0 (getf down1 :prefix))
                      (format nil "before=~a after=~a" (brief top) (brief down1)))
               (check "落点位置 = 章节 1 正文开头（前缀不是文档位置）"
                      (pos= down1
                            (seed pane (eikonal.typesetting:line-box-start-position
                                        (eikonal.typesetting:content-line-line (cdr one)))))
                      (brief down1))
               (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))
               (let ((down2 (press pane :down)))
                 (check "再按向下：落进子章节 1.1 的前缀停靠位"
                        (and (integerp (getf down2 :prefix))
                             (< (getf down2 :prefix) 4))
                        (format nil "down1=~a down2=~a" (brief down1) (brief down2)))
                 (let ((down3 (press pane :down)))
                   (check "从编号再按向下：落到普通段落，离开前缀"
                          (null (getf down3 :prefix))
                          (brief down3))
                   (let ((up1 (press pane :up)))
                     (check "从普通段落按向上：回到子章节编号停靠位"
                            (integerp (getf up1 :prefix))
                            (brief up1))))))
             (ignore-errors (eikonal.editor.surface:document-surface-refresh pane)))
           ;; ---- 鼠标点在编号字符上 ----
           (when one
             (let ((clicked (click-prefix pane one 0)))
               (check "鼠标点在章节 1 的编号首字符上：光标进前缀停靠位 0"
                      (eql 0 (getf clicked :prefix))
                      (brief clicked)))
             (ignore-errors (eikonal.editor.surface:document-surface-refresh pane)))
           (when multi
             (let ((clicked (click-prefix pane multi 1)))
               (check "鼠标点在 1.1 的第二个字符（.）上：停靠位 = 1"
                      (eql 1 (getf clicked :prefix))
                      (brief clicked)))
             (ignore-errors (eikonal.editor.surface:document-surface-refresh pane)))
           ;; ---- Shift+左（选区扩展路径）进前缀 ----
           (when one
             (let* ((start-position
                      (eikonal.typesetting:line-box-start-position
                       (eikonal.typesetting:content-line-line (cdr one))))
                    (at-text (seed pane start-position))
                    (_ (ignore-errors
                         (eikonal.editor.surface:document-surface-set-mark pane)))
                    (extended (press pane :left)))
               (declare (ignore _))
               (check "Shift+左（扩展选区）从文字开头进前缀：盖住最后一个编号字符"
                      (eql 0 (getf extended :prefix))
                      (format nil "text=~a extended=~a" (brief at-text) (brief extended)))
               (check "扩展选区进前缀时 mark 仍保留"
                      (not (null (eikonal.editor.surface:document-surface-mark pane))))
               (ignore-errors
                (eikonal.editor.surface::document-surface-clear-mark pane))
               (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))))
           ;; ---- 图表题注编号同等待遇 ----
           (when cap
             (let* ((line (cdr cap))
                    (position (eikonal.typesetting:line-box-start-position
                               (eikonal.typesetting:content-line-line line)))
                    (text-start (seed pane position))
                    (at-caption (line-start pane)))
               (check "题注行按 C-a：停在题注编号最左字符（caret-prefix = 0）"
                      (eql 0 (getf at-caption :prefix))
                      (format nil "prefix=~s text=~a at=~a"
                              (car cap) (brief text-start) (brief at-caption)))
               (check "题注编号停靠位的 x 比题注文字开头更左"
                      (and (numberp (getf at-caption :x)) (numberp (getf text-start :x))
                           (< (getf at-caption :x) (getf text-start :x)))
                      (format nil "prefix-x=~,2f text-x=~,2f"
                              (getf at-caption :x) (getf text-start :x)))
               (check "题注编号里不可编辑（edit-at-caret-p 为 NIL）"
                      (not (eikonal.editor.surface::document-surface-edit-at-caret-p pane)))
               (ignore-errors (eikonal.editor.surface:document-surface-refresh pane))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ PREFIX-CURSOR-PARITY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ PREFIX-CURSOR-PARITY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PREFIX-CURSOR-PARITY-FAILED~%") (uiop:quit 1)))
  (error (e)
    (format t "~&@@@ ERROR-OUTER: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1))))
