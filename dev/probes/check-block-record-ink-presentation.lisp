;;; check-block-record-ink-presentation.lisp --- RD2.1/RD2.2: block record ink and
;;; block presentation count.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-block-record-ink-presentation.lisp
;;;
;;; RD2.1: a TYPESET-BLOCK-RECORD replays under the ink captured from the pane,
;;; not the old pure-black default.  RD2.2: the block presentation comes only
;;; from PAINT-BOX's NOTE-TYPESET-BLOCK-PRESENTATION, not a second record from
;;; PAINT-DOCUMENT-ITEM.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-rd2-state-~d" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun red-p (color)
  (multiple-value-bind (red green blue) (eikonal.clim:color-rgb color)
    (and (> red 0.99) (< green 0.01) (< blue 0.01))))

;;; RD2.1: replay uses the record's captured ink.
(let* ((device (eikonal.clim.raster-image:make-raster-device :width 64 :height 64))
       (stream (eikonal.clim:medium-sheet (eikonal.clim:device-medium device)))
       (red (eikonal.clim:make-rgb-color 1 0 0))
       (seen nil)
       (box (eikonal.typesetting:make-box :width 20 :height 8 :depth 2))
       (record (eikonal.typesetting.clim:make-typeset-block-record
                box :x 0 :y 0 :ink red
                :painter (lambda (target layout x y)
                           (declare (ignore layout x y))
                           (setf seen (eikonal.clim:medium-ink target))))))
  (unwind-protect
       (progn
         (check "record 保存传入 ink"
                (red-p (eikonal.clim:displayed-output-record-ink record)))
         (eikonal.clim:with-drawing-options
             (stream :ink (eikonal.clim:make-rgb-color 0 0 0))
           (eikonal.clim:replay-output-record record stream))
         (check "replay 采用 record ink 而不是 stream 当前黑色"
                (and seen (red-p seen))
                (format nil "seen=~s" seen)))
    (ignore-errors (eikonal.clim:device-end device))))

;;; RD2.2: one block presentation per block, recorded by PAINT-BOX.
(defparameter *document-path*
  (format nil "/tmp/eikonal-block-presentation-~d.md" (random 1000000)))
(with-open-file (out *document-path* :direction :output :if-exists :supersede)
  (format out "# Block presentation probe~%~%```lisp~%(+ 1 2)~%```~%~%tail~%"))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)
(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-block-presentations :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let ((pane (eikonal.editor.api:editor-window eikonal.clim:*application-frame*)))
          (eikonal.clim:redisplay-frame-pane eikonal.clim:*application-frame*
                                             pane :force-p t)
          (let ((block-records 0)
                (presentations '())
                (depths '()))
            (labels ((walk (record depth)
                       (eikonal.clim:map-over-output-records
                        (lambda (child)
                          (when (typep child
                                       'eikonal.typesetting.clim:typeset-block-record)
                            (incf block-records))
                          (when (typep child 'eikonal.clim:presentation)
                            (let ((kind (eikonal.presentation:presentation-kind-for-type
                                         (eikonal.clim:presentation-type child))))
                              (when (member kind
                                            '(:heading :table-cell :list-item
                                              :code-block :quote :block))
                                (push kind presentations)
                                (push (cons kind depth) depths))))
                          (walk child (1+ depth)))
                        record)))
              (walk (eikonal.clim:stream-output-history pane) 0))
            (setf cl-user::*result*
                  (list :blocks block-records
                        :presentations (nreverse presentations)
                        :depths (nreverse depths))))))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "block presentation probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-block-presentations))
       (wait-until (lambda () (or *result* *error*)))
       (if *error*
           (check "块 presentation 探针没有报错" nil (princ-to-string *error*))
           (let ((blocks (getf *result* :blocks))
                 (presentations (getf *result* :presentations))
                 (depths (getf *result* :depths)))
             (check "创建了块记录" (and (integerp blocks) (plusp blocks))
                    (format nil "blocks=~s" blocks))
             (check "每个块只有一条 presentation"
                    (= blocks (length presentations))
                    (format nil "blocks=~s presentations=~s" blocks presentations))
             (check "标题块 presentation 为 :heading"
                    (= 1 (count :heading presentations))
                    (format nil "kinds=~s depths=~s" presentations depths))
             (check "代码块 presentation 为 :code-block"
                    (= 1 (count :code-block presentations))
                    (format nil "kinds=~s depths=~s" presentations depths))
             (check "没有 PAINT-DOCUMENT-ITEM 多记的通用 :block"
                    (zerop (count :block presentations))
                    (format nil "kinds=~s" presentations)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *document-path*)))

(format t "~&@@@ block record ink/presentation：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLOCK-RECORD-INK-PRESENTATION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLOCK-RECORD-INK-PRESENTATION-FAILED~%") (uiop:quit 1)))
