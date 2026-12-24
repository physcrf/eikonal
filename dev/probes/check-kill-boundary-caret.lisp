;;; check-kill-boundary-caret.lisp --- 删掉一节标题行和它的正文行之后，光标停在上一节
;;; 末尾（= 下一节标题块前面的缝隙），按「下」不能跳过下一节标题行直接落到正文行。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-kill-boundary-caret.lisp
;;;
;;; 用户 2026-12-24：「我删除章节行和后面内容之后，光标停在章节末尾，按下直接跳过下一个
;;; 章节行到了内容行。再返回来又正常了」。文档形状照 derivations.eikon 的页面树：标题块
;;; 紧接着上一节正文（中间没有 :line-break）。正文末尾的规范缝隙就是标题块前面的顶层块
;;; 边界；排版把光标画在上一行行尾，`%layout-fold-block-gap` 却把它折进标题块第一行的
;;; 行首，于是按「下」是从标题行往下走，直接落到标题后面的正文行。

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

(eikonal.base:define-mode probe-kill-boundary-mode
    (:description "Probe caret at block boundary" :lighter "PKB"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-kill-boundary-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defparameter *alpha* "Alpha body one goes here and is long.")
(defparameter *beta* "Beta body two goes here and is long.")
(defparameter *gamma* "Gamma body three goes here and is long.")

(defun make-probe-document ()
  "标题块紧接上一节正文（derivations.eikon 的页面树形状：中间没有 :line-break）。"
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "T"))
   :nodes (list
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "Ha"))
            :attributes (list :level 1))
           (eikonal.document:make-text-run *alpha*)
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "Hb"))
            :attributes (list :level 1))
           (eikonal.document:make-text-run *beta*)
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
  "光标所在顶层节点的文字前缀。"
  (let* ((path (and position (eikonal.document:document-position-path position)))
         (node (and path (plusp (length path))
                    (ignore-errors
                      (eikonal.document:document-node-at document (aref path 0))))))
    (if node
        (subseq (eikonal.document:node-plain-text node) 0
                (min 20 (length (eikonal.document:node-plain-text node))))
        (format nil "?~s" path))))

(defun document-shape (document)
  "顶层节点形状（诊断用，压缩）。"
  (let ((out (make-string-output-stream)) (objects 0))
    (flet ((flush-objects ()
             (when (plusp objects)
               (format out " O*~d" objects)
               (setf objects 0))))
      (dotimes (i (eikonal.document:document-node-count document))
        (let* ((node (eikonal.document:document-node-at document i))
               (kind (eikonal.document:node-kind node)))
          (if (eq kind :inline-object)
              (incf objects)
              (progn
                (flush-objects)
                (let ((text (eikonal.document:node-plain-text node)))
                  (when (or (eq kind :block) (> (length text) 5))
                    (format out " ~d:~(~a~)[~a]" i kind
                            (subseq text 0 (min 5 (length text))))))))))
      (flush-objects))
    (get-output-stream-string out)))

(defun caret-content-line (pane)
  "光标细胞所在的显示行（content-line 结构）。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (cell (and layout caret (eikonal.typesetting:caret-cell layout caret))))
    (and cell (eikonal.typesetting:caret-cell-line layout cell))))

(defun place-caret (pane position)
  (eikonal.editor.surface:document-surface-apply-caret pane position :prefix nil))

(defun kill-line-at (pane prefix offset)
  "在 PREFIX/OFFSET 放光标，按 C-S-Backspace 的路径删整行。"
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

(defun run ()
  (let* ((document (make-probe-document))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-kill-boundary-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "kill boundary probe")))
    (unwind-protect
         (let ((pane (wait-until
                      (lambda ()
                        (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                          (and pane
                               (eikonal.editor.surface:document-surface-session pane)
                               (eikonal.editor.surface:document-surface-layout pane)
                               pane)))
                      :seconds 10)))
           (unless pane
             (check "frame/session 就绪" nil "未就绪")
             (return-from run nil))
           (sleep 0.3)
           ;; 用户的操作：删掉 Hb 的标题行和它后面的正文行。
           (kill-line-at pane "Hb" 0)
           (kill-line-at pane "Beta" 0)
           (let* ((s (eikonal.editor.surface:document-surface-session pane))
                  (doc (eikonal.base:session-document s))
                  (layout (eikonal.editor.surface:document-surface-layout pane))
                  (p0 (eikonal.editor.surface:document-surface-caret pane))
                  (index (eikonal.document:document-position-index p0))
                  (node (ignore-errors (eikonal.document:document-node-at doc index)))
                  (lines (eikonal.typesetting::layout-content-lines layout))
                  (block-line (ignore-errors
                                (eikonal.typesetting::layout-line-index
                                 layout (eikonal.document:document-position-from-path
                                         doc (vector index 0) 0))))
                  (block-index (and block-line (position block-line lines :test #'eq)))
                  (cell-line (ignore-errors (caret-content-line pane))))
             (check "删除后光标停在下一节标题块前面的缝隙上"
                    (and node (eq (eikonal.document:node-kind node) :block)
                         (zerop (eikonal.document:document-position-offset p0)))
                    (format nil "位置=(~d ~d) 形状=~a"
                            index (eikonal.document:document-position-offset p0)
                            (document-shape doc)))
             (check "删除后光标细胞落在标题行的上一行"
                    (and cell-line block-index (> block-index 0)
                         (eq cell-line (aref lines (1- block-index))))
                    (format nil "光标行同标题行=~s 光标行=~s 标题行=~s"
                            (and cell-line block-line (eq cell-line block-line))
                            (and cell-line t) (and block-line t)))
             ;; 按下：必须落在下一节标题行，不能跳过它到正文行。
             (eikonal.editor.surface:document-surface-move pane :display-line :down)
             (let ((p1 (eikonal.editor.surface:document-surface-caret pane)))
               (check "从上一节末尾按「下」落在下一节标题行"
                      (eql 0 (search "Hc" (caret-label doc p1)))
                      (format nil "标签=~s" (caret-label doc p1)))
               (eikonal.editor.surface:document-surface-move pane :display-line :down)
               (let ((p2 (eikonal.editor.surface:document-surface-caret pane)))
                 (check "从标题行按「下」落到标题后的正文行"
                        (eql 0 (search "Gamma" (caret-label doc p2)))
                        (format nil "标签=~s" (caret-label doc p2)))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%" (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ KILL-BOUNDARY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (format t "~&@@@ 失败：~a | ~a~%" (first f) (second f)))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ KILL-BOUNDARY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ KILL-BOUNDARY-FAILED~%") (uiop:quit 1)))
