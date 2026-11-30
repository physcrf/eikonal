;;; 审计：纯光标移动/选区/公式移动不得整块 REFRESH（CR1.2）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-caret-repaint.lisp
;;;
;;; 2026-11-30 用户报「编辑面板光标卡顿、复制选区尤其卡、数学模式也卡」：根因是
;;; 每次移动都 DOCUMENT-SURFACE-REFRESH 整块窗格（475 节点书页 70–80ms）。修复
;;; 后普通/选区/公式移动走局部重画。这个审计把「不整块刷新」固定住：把
;;; REPAINT-RECT 改回 REFRESH 时它必须红。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon" :verbose nil))

(defun %probe-range (start end)
  (eikonal.document:make-document-range
   (eikonal.document:make-document-position 0 start)
   (eikonal.document:make-document-position 0 end)))

(defun %probe-range->pair (range)
  (list (eikonal.document:document-position-offset
         (eikonal.document:document-range-start range))
        (eikonal.document:document-position-offset
         (eikonal.document:document-range-end range))))

(defun command (name)
  (or (find-symbol (string-upcase name) :eikonal.editor.base)
      (error "找不到命令 ~a" name)))

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-caret-repaint/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defparameter *path* (merge-pathnames "caret.eikon" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string
   (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: eikonal.math~%(eikonal.base:document \"hello \" (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var \"x\") #\\= 1)) \" world\")~%")
   out))

;;; CR1.7：拖选 mark 提升时用「旧选区减新选区 / 新选区减旧选区」画变化区。
(let ((difference (symbol-function
                   'eikonal.editor.base::%document-range-difference)))
  (check "拖选区间差：中间挖空给左右两段"
         (equal (mapcar #'%probe-range->pair
                        (funcall difference (%probe-range 0 10)
                                 (%probe-range 3 7)))
                '((0 3) (7 10)))
         nil)
  (check "拖选区间差：不相交给原区间"
         (equal (mapcar #'%probe-range->pair
                        (funcall difference (%probe-range 0 5)
                                 (%probe-range 5 10)))
                '((0 5)))
         nil)
  (check "拖选区间差：被完全覆盖给 NIL"
         (null (funcall difference (%probe-range 3 7)
                        (%probe-range 0 10)))
         nil))

(defparameter *frame* nil)

(defvar *refresh-count* 0)
(defvar *rect-count* 0)
(defvar *object-count* 0)

(defmacro with-repaint-counters (&body body)
  "包住 DOCUMENT-SURFACE-{REFRESH,REPAINT-RECT,REPAINT-INLINE-OBJECT} 计数。"
  `(let ((original-refresh (symbol-function 'eikonal.editor.base::document-surface-refresh))
         (original-rect (symbol-function 'eikonal.editor.base::document-surface-repaint-rect))
         (original-object (symbol-function 'eikonal.editor.base::document-surface-repaint-inline-object)))
     (unwind-protect
          (progn
            (setf *refresh-count* 0 *rect-count* 0 *object-count* 0
                  (symbol-function 'eikonal.editor.base::document-surface-refresh)
                  (lambda (&rest args)
                    (incf *refresh-count*)
                    (apply original-refresh args))
                  (symbol-function 'eikonal.editor.base::document-surface-repaint-rect)
                  (lambda (&rest args)
                    (incf *rect-count*)
                    (apply original-rect args))
                  (symbol-function 'eikonal.editor.base::document-surface-repaint-inline-object)
                  (lambda (&rest args)
                    (incf *object-count*)
                    (apply original-object args)))
            ,@body)
       (setf (symbol-function 'eikonal.editor.base::document-surface-refresh)
             original-refresh
             (symbol-function 'eikonal.editor.base::document-surface-repaint-rect)
             original-rect
             (symbol-function 'eikonal.editor.base::document-surface-repaint-inline-object)
             original-object))))

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "caret repaint audit"))

(unwind-protect
     (progn
       (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.3)
       (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
              (session (and surface
                            (eikonal.editor.api:document-surface-session surface)))
              (document (and session (eikonal.editor.api:session-document session)))
              (view-state (and session (eikonal.editor.api:session-view-state session)))
              (formula-index
                (loop for index from 0 below (eikonal.document:document-node-count document)
                      for node = (eikonal.document:document-node-at document index)
                      when (and (eq (eikonal.document:node-kind node) :inline-object)
                                (typep (eikonal.document:node-object node)
                                       'eikonal.math:formula))
                        return index)))
         (setf (eikonal.editor.base::focus-target *frame*) :editor)
         (let ((eikonal.clim:*application-frame* *frame*))
           ;; 普通文字右移：有局部重画，没有整块刷新。
           (setf (eikonal.editor.api:view-state-caret view-state)
                 (eikonal.document:make-document-position 0 0))
           (with-repaint-counters
             (funcall (command "COM-DOCUMENT-SURFACE-RIGHT")))
           (check "普通文字右移不整块刷新"
                  (and (zerop *refresh-count*) (plusp *rect-count*))
                  (format nil "refresh=~d rect=~d" *refresh-count* *rect-count*))
           ;; Shift+右扩选：同样只重画变化区。
           (eikonal.editor.base:document-surface-set-mark surface)
           (with-repaint-counters
             (funcall (command "COM-DOCUMENT-SURFACE-EXTEND-SELECTION") :right))
           (check "Shift+右扩选不整块刷新"
                  (and (zerop *refresh-count*) (plusp *rect-count*))
                  (format nil "refresh=~d rect=~d" *refresh-count* *rect-count*))
           (eikonal.editor.base:document-surface-clear-mark surface)
           ;; 进公式 + 公式内右移：只重画对象，不整块刷新。
           (setf (eikonal.editor.api:view-state-caret view-state)
                 (eikonal.document:make-document-position formula-index 0))
           (with-repaint-counters
             (funcall (command "COM-DOCUMENT-SURFACE-RIGHT"))
             (funcall (command "COM-DOCUMENT-SURFACE-RIGHT")))
           (check "公式移动只重画对象、不整块刷新"
                  (and (zerop *refresh-count*) (plusp *object-count*))
                  (format nil "refresh=~d object=~d rect=~d"
                          *refresh-count* *object-count* *rect-count*))))
       (eikonal.clim:frame-exit *frame*)
       (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(unless (report-audit :label "光标重画")
  (uiop:quit 1))
