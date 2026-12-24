;;; check-line-move-skip-heading.lisp --- 删除章节行和后面的内容之后，从上一节末尾按「下」
;;; 不能跳过下一节的标题行直接落到它的内容行。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-line-move-skip-heading.lisp
;;;
;;; 用户 2026-12-24：「删除章节行和后面内容之后，光标停在章节末尾，按下直接跳过下一个章节行
;;; 到了内容行。再返回来又正常了」。文档形状照 derivations.eikon：标题块后面直接跟正文
;;; （中间没有 :line-break），上一节正文和下一节标题之间隔一个 :line-break。光标停在
;;; 上一节末尾（行的最右端）时，标题行比它窄而且居中，像素命中落在标题行行尾缝隙上，
;;; 那个缝隙解析到标题后面的正文行 —— 标题行整行被跳过。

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

(eikonal.base:define-mode probe-line-move-mode
    (:description "Probe line move after kill" :lighter "PLM"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-line-move-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
(defvar *diag* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun note (control &rest args)
  (push (apply #'format nil control args) *diag*))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defparameter *alpha* "Alpha body one goes here and is long.")
(defparameter *beta* "Beta body two goes here and is long.")
(defparameter *gamma* "Gamma body three goes here and is long.")

(defun make-probe-document ()
  "标题块后面直接跟正文（derivations.eikon 同形），上一节正文与下一节标题之间是 :line-break。"
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "T"))
   :nodes (list
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "Ha"))
            :attributes (list :level 1))
           (eikonal.document:make-text-run *alpha*)
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "Hb"))
            :attributes (list :level 1))
           (eikonal.document:make-text-run *beta*)
           (eikonal.document:make-line-break)
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "Hc"))
            :attributes (list :level 1))
           (eikonal.document:make-text-run *gamma*))))

(defun find-text-position (document prefix offset)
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

(defun caret-label (document position)
  "光标所在顶层节点的文字前缀（检查/诊断用；路径只看第一个下标）。"
  (let* ((path (eikonal.document:document-position-path position))
         (node (and (plusp (length path))
                    (ignore-errors
                      (eikonal.document:document-node-at document (aref path 0))))))
    (if node
        (subseq (eikonal.document:node-plain-text node) 0
                (min 20 (length (eikonal.document:node-plain-text node))))
        (format nil "?~s" path))))

(defun caret-line-y (pane)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (cell (and layout caret
                    (eikonal.typesetting:caret-cell layout caret))))
    (and cell (nth-value 1 (eikonal.typesetting:caret-cell-geometry layout cell)))))

(defun line-label (document line)
  (caret-label document
               (eikonal.typesetting:line-box-start-position
                (eikonal.typesetting::content-line-line line))))

(defun heading-line (pane document prefix)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (eikonal.typesetting::layout-content-lines layout)))
    (loop for i below (length lines)
          when (eql 0 (search prefix (line-label document (aref lines i))))
            return (aref lines i))))

(defun caret-line-object (pane)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (cell (and layout (eikonal.typesetting:caret-cell
                            layout (eikonal.editor.surface:document-surface-caret pane)))))
    (and cell (eikonal.typesetting:caret-cell-line layout cell))))

(defun place-caret (pane position)
  (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil))

(defun kill-line-at (pane prefix offset)
  "在 PREFIX/OFFSET 放光标，按 Shift-C-Backspace 的路径删整行。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (eikonal.base:session-document session))
         (position (find-text-position document prefix offset)))
    (unless position (return-from kill-line-at nil))
    (place-caret pane position)
    (let* ((current (eikonal.editor.surface:document-surface-session pane))
           (range (eikonal.editor.surface::document-editor-source-line-range pane current)))
      (when range
        (eikonal.editor.surface::%document-editor-kill-range pane current range)))
    t))

(defun down (pane)
  (eikonal.editor.surface:document-surface-move pane :display-line :down))

(defun up (pane)
  (eikonal.editor.surface:document-surface-move pane :display-line :up))

(defun dump-lines (pane document)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (eikonal.typesetting::layout-content-lines layout)))
    (loop for i below (length lines)
          for l = (aref lines i)
          do (let* ((p (eikonal.typesetting:line-box-start-position
                        (eikonal.typesetting::content-line-line l)))
                    (y (eikonal.typesetting::content-line-y l)))
               (note "行 ~d y=~,1f 行首=~s/~d"
                     i y (caret-label document p)
                     (eikonal.document:document-position-offset p))))))

(defun run ()
  (let* ((document (make-probe-document))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-line-move-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "line move probe")))
    (unwind-protect
         (progn
           (unless (wait-until
                    (lambda ()
                      (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                        (and pane
                             (eikonal.editor.surface:document-surface-session pane)
                             (eikonal.editor.surface:document-surface-layout pane)))))
             (check "frame/session 就绪" nil "未就绪")
             (return-from run nil))
           (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
             (wait-until (lambda ()
                           (let ((layout (eikonal.editor.surface:document-surface-layout pane)))
                             (and layout
                                  (some (lambda (l)
                                          (eql 0 (search "Hc" (caret-label
                                                               (eikonal.base:session-document
                                                                (eikonal.editor.surface:document-surface-session pane))
                                                               (eikonal.typesetting:line-box-start-position
                                                                (eikonal.typesetting::content-line-line l))))))
                                        (coerce (eikonal.typesetting::layout-content-lines layout) 'list)))))
                         :seconds 3)
             ;; 用户的操作：删掉 Hb 的标题行和它后面的正文行。
             (kill-line-at pane "Hb" 0)
             (kill-line-at pane "Beta" 0)
             ;; 光标停在上一节末尾（上一节正文行行尾）。
             (let* ((s (eikonal.editor.surface:document-surface-session pane))
                    (doc (eikonal.base:session-document s)))
               (dump-lines pane doc)
               (place-caret pane (find-text-position doc "Alpha" (length *alpha*)))
               (let ((y0 (caret-line-y pane))
                     (p0 (eikonal.editor.surface:document-surface-caret pane)))
                 (note "上一节末尾：标签=~s 行y=~s" (caret-label doc p0) y0)
                 ;; 光标 x 在标题行右缘之外（上一节的行比居中的标题行宽）时按「下」：
                 ;; 直接以 goal-x 极端值走纵向邻居，落点必须是标题行自己。
                 (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
                        (cell (eikonal.typesetting:caret-cell layout p0))
                        (target (heading-line pane doc "Hc"))
                        (next (eikonal.typesetting:caret-cell-vertical
                               layout cell :down :goal-x 400))
                        (line (and next (eikonal.typesetting:caret-cell-line layout next))))
                   (note "goal-x 极限按下：落点行=~a"
                         (and line (line-label doc line)))
                   (check "光标 x 越过标题行右缘时按「下」仍落在标题行"
                          (and target line (eq line target))
                          (format nil "落点行=~s" (and line (line-label doc line)))))
                 (down pane)
                 (let ((y1 (caret-line-y pane))
                       (p1 (eikonal.editor.surface:document-surface-caret pane)))
                   (note "按下：标签=~s 行y=~s" (caret-label doc p1) y1)
                   (check "从上一节末尾按「下」落在下一节标题行"
                          (eql 0 (search "Hc" (caret-label doc p1)))
                          (format nil "标签=~s" (caret-label doc p1)))
                   (check "落点真的换到下一行"
                          (and (numberp y0) (numberp y1) (> y1 y0))
                          (format nil "y0=~s y1=~s" y0 y1))
                   ;; 再按「上」回到上一节末尾，再按「下」仍应落在标题行。
                   (up pane)
                   (note "再按上：标签=~s" (caret-label doc (eikonal.editor.surface:document-surface-caret pane)))
                   (down pane)
                   (let ((p3 (eikonal.editor.surface:document-surface-caret pane)))
                     (note "再按下：标签=~s" (caret-label doc p3))
                     (check "回来再按「下」仍落在下一节标题行"
                            (eql 0 (search "Hc" (caret-label doc p3)))
                            (format nil "标签=~s" (caret-label doc p3))))
                   ;; 从标题行再按「下」应到它后面的正文行。
                   (down pane)
                   (let ((p4 (eikonal.editor.surface:document-surface-caret pane)))
                     (note "从标题行按下：标签=~s" (caret-label doc p4))
                     (check "从标题行按「下」落到标题后的正文行"
                            (eql 0 (search "Gamma" (caret-label doc p4)))
                            (format nil "标签=~s" (caret-label doc p4)))))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (ignore-errors (sb-debug:print-backtrace :count 18))))

(dolist (line (reverse *diag*))
  (format t "~&@@@ ~a~%" line))
(format t "~&@@@ LINE-MOVE-SKIP-HEADING：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 110 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ LINE-MOVE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LINE-MOVE-FAILED~%") (uiop:quit 1)))
