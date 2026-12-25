;;; check-inline-formula-relayout.lisp --- 行内公式原地追加字符后必须重算宽度。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-inline-formula-relayout.lisp
;;;
;;; 用户 2026-12-25 报「在行内公式节点里追加字符后，公式与后继正文重叠（宽度不重算）」。
;;; 页面上出问题的公式在列表项块里（(block :list-item (list "…" (math …) " …"))），
;;; 所以两种形状都验：顶层段落里的行内公式、块（列表项）里的行内公式。
;;;
;;; 契约：在行内公式里原地追加字符（obj 保持 EQ，只记一次对象编辑）之后
;;;   * 版面里那个行内对象盒必须跟着变宽；
;;;   * 盒宽等于当场量出的公式宽（INLINE-OBJECT-METRICS）—— 版面用的就是新宽，
;;;     后继正文按新宽接在后面，不再压在公式身上。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-inline-relayout-mode
    (:description "Probe inline formula relayout" :lighter "PIR"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-inline-relayout-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *data* nil)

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

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane)
                       (eikonal.editor.surface:document-surface-layout pane))))))

(defun new-formula ()
  (eikonal.math:make-math-formula (eikonal.math:seq #\x #\= 1) :style :inline))

(defun paragraph-document ()
  "顶层段落：文字 + 行内公式 + 文字。"
  (let ((formula (new-formula)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "ab ")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run " cd")))
            formula)))

(defun list-item-document ()
  "列表项块：和用户页面上的那一行同形。"
  (let ((formula (new-formula)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-block
                           :list-item
                           (list (eikonal.document:make-text-run "ab ")
                                 (eikonal.document:make-inline-object formula)
                                 (eikonal.document:make-text-run " cd")))))
            formula)))

(defun box-children (box)
  "盒里包着的子盒（任何盒类型都按槽位通用地找）。"
  (let ((out '()))
    (dolist (slot (ignore-errors (sb-mop:class-slots (class-of box))))
      (let ((value (ignore-errors
                    (slot-value box (sb-mop:slot-definition-name slot)))))
        (cond ((eikonal.typesetting::box-p value) (push value out))
              ((or (listp value) (vectorp value))
               (dolist (e (if (vectorp value) (coerce value 'list) value))
                 (when (eikonal.typesetting::box-p e) (push e out)))))))
    (nreverse out)))

(defun flatten-boxes (box)
  "按顺序摊平盒树：块里的行、hbox 的子盒都摊出来；行内对象盒整个当叶子。"
  (if (or (typep box 'eikonal.typesetting.clim:typeset-object-box)
          (null (box-children box)))
      (list box)
      (loop for kid in (box-children box) append (flatten-boxes kid))))

(defun object-box-width (pane)
  "版面里第一个行内对象盒的宽度（块里的也算：把每行的盒树摊平找）。"
  (let ((layout (eikonal.editor.surface:document-surface-layout pane)))
    (dolist (entry (coerce (eikonal.typesetting:layout-lines layout) 'list) nil)
      (let* ((lb (or (ignore-errors
                      (eikonal.typesetting:content-line-line entry))
                     entry))
             (boxes (handler-case
                        (progn (eikonal.typesetting:ensure-line-boxes layout lb)
                               (eikonal.typesetting:line-box-boxes lb))
                      (error () nil))))
        (when boxes
          (let ((object (find-if (lambda (b)
                                   (typep b 'eikonal.typesetting.clim:typeset-object-box))
                                 (loop for b in boxes append (flatten-boxes b)))))
            (when object
              (return (eikonal.typesetting:box-width object)))))))))

(defun probe-case (label builder)
  (multiple-value-bind (document formula) (funcall builder)
    (let* ((session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-inline-relayout-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title label)))
      (unwind-protect
           (progn
             (check (format nil "~a：frame/session 就绪" label) (wait-session frame))
             (let* ((pane (frame-pane frame))
                    (w0 (object-box-width pane)))
               (check (format nil "~a：初始公式盒量得到" label) w0)
               ;; 原地追加字符：重排公式 + 通知文档一次对象编辑（编辑路径就是这样）。
               (eikonal.math::retypeset-formula
                formula (eikonal.math:seq #\x #\= 1 #\0 #\0 #\0))
               (eikonal.editor.api:note-document-object-edit
                document (lambda () nil) (lambda () nil) :node-index 0)
               (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
               (let ((w1 (object-box-width pane))
                     (fresh (eikonal.editor.api:inline-object-metrics formula pane)))
                 (push (format nil "~a w0=~,1f w1=~,1f fresh=~,1f"
                               label (or w0 -1) (or w1 -1) (or fresh -1))
                       *data*)
                 (check (format nil "~a：原地追加字符后版面里的公式盒变宽" label)
                        (and w0 w1 (> w1 w0))
                        (format nil "w0=~,1f w1=~,1f" (or w0 -1) (or w1 -1)))
                 (check (format nil "~a：盒宽等于当场量出的公式宽" label)
                        (and w1 fresh (< (abs (- w1 fresh)) 0.6))
                        (format nil "w1=~,1f fresh=~,1f" (or w1 -1) (or fresh -1)))))
             (ignore-errors (eikonal.clim:frame-exit frame)))
        (sleep 0.2)))))

(handler-bind ((error (lambda (c)
                        (format t "~&@@@ 错误 ~a~%" c)
                        (finish-output)
                        (sb-debug:print-backtrace :count 24 :stream *standard-output*)
                        (finish-output)
                        (uiop:quit 2))))
  (probe-case "段落" #'paragraph-document)
  (probe-case "块" #'list-item-document))

(format t "~&@@@ DATA ~{~a~^ | ~}~%" (nreverse *data*))
(format t "~&@@@ INLINE-FORMULA-RELAYOUT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ INLINE-FORMULA-RELAYOUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ INLINE-FORMULA-RELAYOUT-FAILED~%") (uiop:quit 1)))
