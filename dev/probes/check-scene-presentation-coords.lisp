;;; check-scene-presentation-coords.lisp --- 文本/块 presentation 的坐标在
;;; record 与 scene 两条路径上是否一致。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-scene-presentation-coords.lisp
;;;
;;; 2026-12-09 的审查发现 scene 路径不记 presentation；块已经补上（坐标验过），
;;; 文本因为怕坐标空间不同被关掉。这个探针把同一份文档在两条路径下各画一遍，
;;; 比较 text-run / block 的 bounding box 集合：相等才说明文本也能安全地记。
;;;
;;; 手动探针，不是门禁。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *error* nil)
(defvar *record-text* nil)
(defvar *scene-text* nil)
(defvar *record-block* nil)
(defvar *scene-block* nil)

(defparameter *doc* (format nil "/tmp/eikonal-presentation-coords-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# Coords~%~%text before the block~%~%```lisp~%(+ 1 2)~%```~%~%plain text after the block~%"))

(cl:in-package #:eikonal.editor.base)

(defun coord-snapshot-presentations (pane)
  "Sorted (kind x1 y1 x2 y2) for text-run and block presentations in PANE."
  (let ((rows '()))
    (eikonal.clim:map-over-output-records
     (lambda (record)
       (when (typep record 'eikonal.clim:presentation)
         (let* ((type (eikonal.clim:presentation-type record))
                (kind (cond ((eikonal.clim:presentation-subtypep
                             type 'eikonal.presentation.types:block)
                            :block)
                            ((eikonal.clim:presentation-subtypep
                             type 'eikonal.presentation.types:text-run)
                            :text)
                            (t nil))))
           (when kind
             (multiple-value-bind (x1 y1 x2 y2)
                 (eikonal.clim:bounding-rectangle* record)
               (push (list kind (round x1) (round y1) (round x2) (round y2))
                     rows))))))
     (eikonal.clim:stream-output-history pane))
    (sort rows (lambda (a b)
                 (if (= (second a) (second b))
                     (< (third a) (third b))
                     (< (second a) (second b)))))))

(defun coord-snapshot (pane mode)
  (let ((threshold eikonal.editor.surface::*document-surface-record-path-max-text-length*))
    (unwind-protect
         (progn
           (if (eq mode :scene)
               (progn
                 (setf eikonal.editor.surface::*document-surface-record-path-max-text-length* 0)
                 (setf (eikonal.editor.surface:document-surface-record-path-p pane) nil))
               (setf (eikonal.editor.surface:document-surface-record-path-p pane) t))
           (eikonal.editor.surface:document-surface-refresh pane)
           (coord-snapshot-presentations pane))
      (setf eikonal.editor.surface::*document-surface-record-path-max-text-length* threshold))))

(define-internal-command (com-probe-presentation-coords :command-table global-table) ()
  (setf cl-user::*error* nil
        cl-user::*record-text* nil cl-user::*scene-text* nil
        cl-user::*record-block* nil cl-user::*scene-block* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame))
               (record (coord-snapshot pane :record))
               (scene (coord-snapshot pane :scene)))
          (setf cl-user::*record-block* (remove-if-not (lambda (r) (eq (first r) :block)) record)
                cl-user::*record-text* (remove-if-not (lambda (r) (eq (first r) :text)) record)
                cl-user::*scene-block* (remove-if-not (lambda (r) (eq (first r) :block)) scene)
                cl-user::*scene-text* (remove-if-not (lambda (r) (eq (first r) :text)) scene))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "presentation coords probe"))
       (check "离屏 editor frame 起来"
              (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-presentation-coords))
       (wait-until (lambda () (or *error* *record-text*)) :seconds 8)
       (if *error*
           (check "presentation 坐标采集" nil (princ-to-string *error*))
           (progn
             (check "record 路径有 block 和 text presentation"
                    (and *record-block* *record-text*)
                    (format nil "block=~d text=~d" (length *record-block*) (length *record-text*)))
             (check "scene 路径的 block 坐标与 record 一致"
                    (equal *record-block* *scene-block*)
                    (format nil "record=~s scene=~s" *record-block* *scene-block*))
             ;; scene 会多记代码块里的 text 盒（record 路径不记）；多出来的盒子必须
             ;; 落在某个 block 盒里，不能是坐标错位的“幽灵”。
             (let* ((only-record (set-difference *record-text* *scene-text* :test #'equal))
                    (only-scene (set-difference *scene-text* *record-text* :test #'equal)))
               (check "record 的 text 盒都在 scene 里"
                      (null only-record)
                      (format nil "only-record=~s" only-record))
               (check "scene 多出的 text 盒都在 block 盒内"
                      (every (lambda (row)
                               (let ((cx (/ (+ (second row) (fourth row)) 2))
                                     (cy (/ (+ (third row) (fifth row)) 2)))
                                 (some (lambda (block)
                                         (let ((x1 (second block)) (y1 (third block))
                                               (x2 (fourth block)) (y2 (fifth block)))
                                           (and (<= x1 cx x2) (<= y1 cy y2))))
                                       *record-block*)))
                             only-scene)
                      (format nil "only-scene=~s" only-scene)))
             (format t "~&record text=~s~%scene  text=~s~%" *record-text* *scene-text*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ SCENE-PRESENTATION-COORDS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SCENE-PRESENTATION-COORDS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SCENE-PRESENTATION-COORDS-FAILED~%") (uiop:quit 1)))
