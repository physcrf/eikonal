;;; check-heading-formula-caret.lisp --- 标题是行内公式时（「2.1 G」）光标异常。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-heading-formula-caret.lisp
;;;
;;; 用户 2026-12-15：「2.1 G 那里光标异常」。
;;;
;;; mnd.eikon 的 2.1 标题内容是行内公式 G，不是文字：
;;;   (block-page :heading (list (math-formula ... :style :inline)) :attributes (:level 2))
;;; 公式是标题块的孩子（文档位置路径 #(block 0)）。光标停在它左/右边界时：
;;;   * 必须认成行内对象旁的光标：宽度默认英文半角字符宽（用户 2026-12-15，不用 2px 细条）；
;;;   * INLINE-OBJECT-AT-CARET / BEFORE-CARET 也要认出块内对象（Enter/方向键进公式）。
;;; 旧代码只看顶层节点下标（拿到的是块节点），两条都失败。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-heading-formula-mode
    (:description "Probe heading formula caret" :lighter "PHF"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-heading-formula-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defvar *probe-frame* nil)
(defvar *probe-document* nil)

(defun heading-formula-document ()
  "标题 The Model、标题（行内公式 G）、正文；第二块是「2.1 G」的树形。"
  (let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq #\G) :style :inline))
         (heading (eikonal.document:make-block
                   :heading
                   (list (eikonal.document:make-inline-object formula))
                   :attributes (list :level 2))))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-block
                           :heading
                           (list (eikonal.document:make-text-run "The Model"))
                           :attributes (list :level 1))
                          heading
                          (eikonal.document:make-text-run "Body text.")))
            formula)))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (loop repeat 1000
        until (let ((pane (frame-pane frame)))
                (and pane
                     (eikonal.editor.surface:document-surface-session pane)
                     (eikonal.editor.surface:document-surface-layout pane)))
        do (sleep 0.01))
  (let ((pane (frame-pane frame)))
    (and pane
         (eikonal.editor.surface:document-surface-session pane)
         (eikonal.editor.surface:document-surface-layout pane))))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent width character style)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :path (and caret (eikonal.document:document-position-path caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :x x :y y :width width :character character :style style
            :blank (eikonal.editor.surface:document-surface-blank-caret-width
                    pane ascent descent)
            :adjacent (and (eikonal.editor.surface::document-surface-inline-object-adjacent-p
                            pane)
                           t)
            :on-line (and (eikonal.editor.surface::document-surface-object-on-caret-line-p
                           pane)
                          t)
            :object (and (eikonal.editor.surface:document-surface-inline-object-at-caret pane)
                         t)
            :before (and (eikonal.editor.surface::document-surface-inline-object-before-caret
                          pane)
                         t)))))

(defun brief (caret)
  (format nil "path=~s off=~s x=~,2f w=~s adj=~s on=~s obj=~s before=~s"
          (getf caret :path) (getf caret :offset) (or (getf caret :x) -1)
          (getf caret :width) (getf caret :adjacent) (getf caret :on-line)
          (getf caret :object) (getf caret :before)))

(defun seed-caret (session pane path &optional affinity)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position-path path 0)
        (eikonal.editor.surface:document-surface-caret-affinity pane) affinity)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun install-old-behaviour ()
  "把修前的实现装回去，用来验证探针对旧行为确实会红。"
  (setf (fdefinition 'eikonal.editor.surface::%caret-object-node-and-path)
        (lambda (&rest args) (declare (ignore args)) (values nil nil)))
  (setf (fdefinition 'eikonal.editor.base:inline-object-at-position)
        (lambda (document position)
          (let* ((index (eikonal.document:document-position-index position))
                 (count (eikonal.document:document-node-count document)))
            (when (< -1 index count)
              (let ((node (eikonal.document:document-node-at document index)))
                (when (eq (eikonal.document:node-kind node) :inline-object)
                  (values (eikonal.document:node-object node) node)))))))
  (setf (fdefinition 'eikonal.editor.surface::document-surface-inline-object-before-caret)
        (lambda (pane)
          (let* ((session (and pane (eikonal.editor.surface:document-surface-session pane)))
                 (document (and session (eikonal.editor.base::session-document session)))
                 (caret (and session
                             (eikonal.base:view-state-caret
                              (eikonal.base:session-view-state session))))
                 (index (and caret (eikonal.document:document-position-index caret)))
                 (offset (and caret (eikonal.document:document-position-offset caret)))
                 (count (and document (eikonal.document:document-node-count document))))
            (when (and document caret index offset count (plusp index) (zerop offset))
              (let ((node (eikonal.document:document-node-at document (1- index))))
                (when (eq (eikonal.document:node-kind node) :inline-object)
                  (values (eikonal.document:node-object node) node))))))))

(multiple-value-bind (document formula) (heading-formula-document)
  (declare (ignore formula))
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-heading-formula-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "heading formula caret")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame
                 *probe-document* document)
           (check "frame/session 就绪" (and (wait-session frame) t))
           (when (uiop:getenv "OLD_HEADING_FORMULA_CARET")
             (install-old-behaviour))
           (let* ((pane (frame-pane frame))
                  (count (eikonal.document:document-node-count document))
                  (heading-index
                    (loop for i from 0 below count
                          when (some (lambda (child)
                                       (eq (eikonal.document:node-kind child)
                                           :inline-object))
                                     (eikonal.document:node-children
                                      (eikonal.document:document-node-at document i)))
                            return i)))
             (check "标题块里的行内公式是第 2 个节点"
                    (eql 1 heading-index)
                    (format nil "count=~s heading=~s" count heading-index))
             (when heading-index
               (let ((left (seed-caret session pane (vector heading-index 0)))
                     (right (seed-caret session pane (vector heading-index 1))))
                 (format t "~&@@@ 参考：左=~a~%@@@ 参考：右=~a~%"
                         (brief left) (brief right))
                 (check "左边界：光标认成行内对象旁（adjacent/on-line）"
                        (and (getf left :adjacent) (getf left :on-line))
                        (brief left))
                 (check "左边界：光标宽 = 默认半角字符宽（不是 2px 细竖条）"
                        (and (eql (getf left :width) (getf left :blank))
                             (> (getf left :width) 2))
                        (brief left))
                 (check "左边界：INLINE-OBJECT-AT-CARET 认出块内公式"
                        (getf left :object)
                        (brief left))
                 (check "右边界：BEFORE-CARET 认出块内公式"
                        (getf right :before)
                        (brief right))
                 (check "右边界：光标宽 = 默认半角字符宽（不是 2px 细竖条）"
                        (and (eql (getf right :width) (getf right :blank))
                             (> (getf right :width) 2))
                        (brief right))))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ HEADING-FORMULA-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ HEADING-FORMULA-CARET-FAILED~%") (uiop:quit 1)))
