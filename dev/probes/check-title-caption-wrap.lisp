;;; check-title-caption-wrap.lisp --- 文档标题带与图题注必须按版心宽折行
;;;
;;;   sbcl --non-interactive --load dev/probes/check-title-caption-wrap.lisp
;;;
;;; 用户 2026-12-16 报：「mnd.eikon 里面标题没有换行，图片的 caption 也是同样的问题」。
;;;
;;; 判据（离屏 editor frame + 纯类型层，确定性）：
;;;   A. 长图题注在可用宽 300 内折成多行：盒宽 <= 300（旧代码单行 2000+ 宽，冲出版心）。
;;;   B. 题注行数 >= 2 且每行宽 <= 310；盒深随行数变大（多行占位）。
;;;   C. 长文档标题在窗格版心宽内折成多行：title-band 返回 >= 2 行、每行 <= 版心宽。
;;;   D. 标题带高度 >= 两行行距（旧代码高度只按一行算）。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

;;; ---------------------------------------------------------------------------
;;; 图题注（纯类型层）
;;; ---------------------------------------------------------------------------

(cl:defclass probe-stub-image () ())

(cl:defmethod eikonal.typesetting.clim::inline-object-metrics ((object probe-stub-image) stream)
  (declare (ignore object stream))
  (values 100 60 5))

(cl:defun probe-figure-caption-check ()
  (let* ((caption (format nil "~{~a~^ ~}"
                          (loop repeat 40 collect "captionword")))
         (figure (make-instance 'eikonal.eikon::figure-object
                                :image (make-instance 'probe-stub-image)
                                :caption caption))
         (box (eikonal.typesetting.clim::inline-object-typeset-box figure :width 300))
         (lines (and (fboundp 'eikonal.eikon::figure-caption-lines)
                     (eikonal.eikon::figure-caption-lines figure))))
    (values box lines caption)))

;;; ---------------------------------------------------------------------------
;;; 文档标题带（离屏 editor frame）
;;; ---------------------------------------------------------------------------

(cl:in-package #:eikonal.editor.base)

(defun probe-title-wrap (frame)
  (let* ((pane (eikonal.editor.surface::document-surface-pane-of-frame frame))
         (session (eikonal.editor.surface::document-surface-session pane))
         (title (format nil "~{~a~^ ~}"
                        (loop repeat 30 collect "Longheadword")))
         (source (format nil "(PREAMBLE :VERSION 1 :TITLE ~s)~%(DOCUMENT \"body\")"
                         title))
         (mode (eikonal.editor.api:find-mode-for-pathname #p"probe-title.eikon"))
         (document (eikonal.mode:mode-parse-document mode source :path #p"probe-title.eikon")))
    (setf (slot-value session 'eikonal.base::%document) document)
    (sleep 0.2)
    (multiple-value-bind (band-title style ascent descent height lines step)
        (eikonal.editor.surface::document-surface-title-band pane)
      (declare (ignore descent))
      (list :title band-title
            :full (ignore-errors
                    (eikonal.clim:stream-string-width pane band-title
                                                      :text-style style))
            :wrap (eikonal.editor.surface:document-surface-wrap-width pane)
            :pane-width (eikonal.clim:bounding-rectangle-width pane)
            :ascent ascent :height height
            :step step
            :lines (mapcar #'car lines)
            :widths (mapcar #'cdr lines)))))

(define-internal-command (com-probe-title-wrap :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*out*
            (probe-title-wrap eikonal.clim:*application-frame*))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

;;; ---- A/B：图题注折行 ----
(multiple-value-bind (box lines caption)
    (probe-figure-caption-check)
  (let ((box-width (eikonal.typesetting:box-width box))
        (box-depth (eikonal.typesetting:box-depth box)))
    (check "长题注在宽 300 内折行（盒宽 <= 310）"
           (<= box-width 310)
           (format nil "box-width=~a caption-len=~a" box-width (length caption)))
    (check "题注折成多行且每行不超宽"
           (and lines (>= (length lines) 2)
                (every (lambda (line) (<= (* 5 (length line)) 310)) lines))
           (format nil "lines=~a widths=~a"
                   (length lines)
                   (mapcar (lambda (l) (* 5 (length l))) lines)))
    (check "多行题注撑高盒深"
           (and lines (> box-depth (+ 5 4 (* 1.5 10))))
           (format nil "box-depth=~a lines=~a" box-depth (length lines)))))

;;; ---- C/D：标题带折行 ----
(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "title caption wrap probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-title-wrap))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "标题带探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((lines (getf *out* :lines))
              (widths (getf *out* :widths))
              (full (getf *out* :full))
              (height (getf *out* :height))
              (step (getf *out* :step))
              (ascent (getf *out* :ascent)))
         (check "长标题折成多行"
                (and lines (>= (length lines) 2))
                (format nil "title-lines=~a full=~a" (length lines) full))
         (check "标题每行不超过版心宽"
                (and widths full
                     (every (lambda (w) (and (numberp w) (<= w (/ full 2)))) widths))
                (format nil "max-width=~a full=~a" (reduce #'max widths :initial-value 0) full))
         (check "标题带高度按多行算"
                (and height step (>= height (+ ascent (* (1- (length lines)) step))))
                (format nil "height=~a ascent=~a step=~a lines=~a"
                        height ascent step (length lines)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 标题/题注折行探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
