;;; check-detail-pane.lisp --- MD1.1: shared detail host, lifecycle, and dired migration.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-detail-pane.lisp
;;;
;;; Manual probe, not part of `make test'.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-detail-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)
(defvar *dir* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defvar cl-user::*probe-key* :a)
(defvar cl-user::*probe-render-count* 0)

(defun probe-detail-pane-body ()
  (let* ((frame eikonal.clim:*application-frame*)
             (result '())
             (dir cl-user::*dir*)
             (empty-dir (merge-pathnames "empty/" dir)))
        (flet ((record (label &rest values)
                 (push (list* label values) result)))
          ;; No detail host yet: height must be zero and detach idempotent.
          (record :fresh
                  (detail-pane-attached-p frame)
                  (detail-pane-height-for frame 500)
                  (detail-pane-detach frame)
                  (detail-pane-detach frame))
          ;; Host protocol with a synthetic source.
          (let* ((selected-count 0)
                 (source
                   (make-detail-source
                    :selected (lambda (frame)
                                (declare (ignore frame))
                                (incf selected-count)
                                (values :item cl-user::*probe-key*))
                    :render (lambda (pane item x y width height)
                              (declare (ignore pane item x y width height))
                              (incf cl-user::*probe-render-count*))
                    :height-policy (lambda (height) (declare (ignore height)) 123)
                    :empty-text "（空）")))
            (let ((pane (detail-pane-ensure frame source)))
              (record :protocol
                      pane
                      (eq pane (detail-pane-ensure frame source))
                      (eq pane (frame-detail-pane frame))
                      (eq source (frame-detail-source frame))
                      (detail-pane-attached-p frame)
                      (detail-pane-height-for frame 500)
                      (detail-pane-height-for frame 10)
                      selected-count)
              (let ((before cl-user::*probe-render-count*))
                (record :refresh
                        (detail-pane-refresh frame :force t)
                        (- cl-user::*probe-render-count* before)
                        (detail-pane-refresh frame)
                        (- cl-user::*probe-render-count* before)
                        (progn (setf cl-user::*probe-key* :b)
                               (detail-pane-refresh frame))
                        (- cl-user::*probe-render-count* before)
                        (detail-pane-last-key pane)))
              (record :detach
                      (detail-pane-detach frame)
                      (detail-pane-detach frame)
                      (detail-pane-attached-p frame)
                      (frame-detail-pane frame)
                      (frame-detail-source frame)
                      (detail-pane-height-for frame 500))))
          ;; Dired integration through the temporary document page.
          (let ((eikonal.clim:*application-frame* frame))
            (eikonal.editor.base::open-dired-page dir)
            (sleep 0.15)
            (let* ((pane (frame-detail-pane frame))
                   (source (frame-detail-source frame))
                   (entry (dired-info-selected-entry frame))
                   (key (and entry (dired-entry-path entry))))
              (record :dired-open
                      (detail-pane-attached-p frame)
                      (and pane (typep pane 'detail-pane))
                      (and source t)
                      (detail-pane-height-for frame 500)
                      (default-detail-height 500)
                      (and entry t)
                      key)
              (record :dired-refresh
                      (progn (detail-pane-refresh frame :force t) t)
                      (detail-pane-refresh frame)
                      (detail-pane-last-key pane))
              ;; Move to the next entry: the dired path must update the host key.
              (dired-move-to-entry frame 1)
              (sleep 0.05)
              (let ((entry2 (dired-info-selected-entry frame)))
                (record :dired-move
                        (and entry2 (not (equal (dired-entry-path entry2) key)))
                        (and entry2 (dired-entry-path entry2))
                        (detail-pane-last-key pane)
                        (and entry2 (eq (detail-pane-last-key pane)
                                        (dired-entry-path entry2)))))
              ;; Rendering must work for a file entry and a directory entry.
              (let ((source (frame-detail-source frame)))
                (dolist (entry (list entry (dired-info-selected-entry frame)))
                  (when entry
                    (funcall (detail-source-render source)
                             pane entry 16 16 300 100))))
              ;; Open an empty directory through the same temporary-page path.
              (open-dired-page empty-dir)
              (sleep 0.15)
              (let* ((pane (frame-detail-pane frame))
                     (source (frame-detail-source frame))
                     (entry (dired-info-selected-entry frame)))
                (record :dired-empty
                        (detail-pane-attached-p frame)
                        (null entry)
                        (and pane t)
                        (and source t)
                        (progn (detail-pane-refresh frame :force t) t)))
              ;; Close and reopen: no stale pane/source, remount still works.
              (eikonal.editor.base::close-temporary-document frame)
              (record :dired-closed
                      (detail-pane-attached-p frame)
                      (frame-detail-pane frame)
                      (frame-detail-source frame)
                      (detail-pane-height-for frame 500))
              (open-dired-page dir)
              (sleep 0.15)
              (record :dired-reopened
                      (detail-pane-attached-p frame)
                      (and (dired-info-selected-entry frame) t))))
        (nreverse result))))

(define-internal-command (com-probe-detail-pane :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*out* (probe-detail-pane-body))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *dir* (format nil "/tmp/eikonal-detail-dir-~a/" (random 1000000)))
       (ensure-directories-exist (merge-pathnames "sub/" *dir*))
       (ensure-directories-exist (merge-pathnames "empty/" *dir*))
       (with-open-file (out (merge-pathnames "a.txt" *dir*) :direction :output
                            :if-exists :supersede)
         (write-string "a" out))
       (with-open-file (out (merge-pathnames "sub/b.txt" *dir*) :direction :output
                            :if-exists :supersede)
         (write-string "b" out))
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "detail pane probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (sleep 0.4)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-detail-pane))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "详情宿主探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((fresh (cdr (assoc :fresh *out*)))
              (protocol (cdr (assoc :protocol *out*)))
              (refresh (cdr (assoc :refresh *out*)))
              (detach (cdr (assoc :detach *out*)))
              (dired-open (cdr (assoc :dired-open *out*)))
              (dired-refresh (cdr (assoc :dired-refresh *out*)))
              (dired-move (cdr (assoc :dired-move *out*)))
              (dired-empty (cdr (assoc :dired-empty *out*)))
              (dired-closed (cdr (assoc :dired-closed *out*)))
              (dired-reopened (cdr (assoc :dired-reopened *out*))))
         (format t "~&@@@ 状态 = ~s~%" *out*)
         (check "初始无源高度 0；无宿主时 detach 幂等"
                (and fresh (null (first fresh)) (eql (second fresh) 0)
                     (null (third fresh)) (null (fourth fresh)))
                (format nil "~s" fresh))
         (check "ensure 幂等、记录 source/pane 与高度策略"
                (and protocol
                     (first protocol)
                     (second protocol)
                     (third protocol)
                     (fourth protocol)
                     (fifth protocol)
                     (eql (sixth protocol) 123)
                     (eql (seventh protocol) 123))
                (format nil "~s" protocol))
         (check "key 不变跳过重画；key 变才重画"
                (and refresh
                     (first refresh)
                     (null (third refresh))
                     (fifth refresh)
                     (eq (seventh refresh) :b))
                (format nil "~s" refresh))
         (check "detach 清干净并可重复调用"
                (and detach
                     (first detach)
                     (null (second detach))
                     (null (third detach))
                     (null (fourth detach))
                     (null (fifth detach))
                     (eql (sixth detach) 0))
                (format nil "~s" detach))
         (check "dired 临时页挂上详情，高度沿用 0.40 策略"
                (and dired-open
                     (first dired-open)
                     (second dired-open)
                     (third dired-open)
                     (eql (fourth dired-open) (fifth dired-open))
                     (sixth dired-open)
                     (seventh dired-open))
                (format nil "~s" dired-open))
         (check "dired 刷新：同 key 不重画"
                (and dired-refresh
                     (first dired-refresh)
                     (null (second dired-refresh))
                     (equal (third dired-refresh)
                            (seventh dired-open)))
                (format nil "~s" dired-refresh))
         (check "dired ↓ 后详情选择同步"
                (and dired-move (first dired-move)
                     (second dired-move)
                     (fourth dired-move))
                (format nil "~s" dired-move))
         (check "空目录挂详情且空态不报错"
                (and dired-empty (first dired-empty) (second dired-empty)
                     (third dired-empty) (fourth dired-empty) (fifth dired-empty))
                (format nil "~s" dired-empty))
         (check "关闭临时页摘掉详情，不留悬挂 pane/source"
                (and dired-closed
                     (null (first dired-closed))
                     (null (second dired-closed))
                     (null (third dired-closed))
                     (eql (fourth dired-closed) 0))
                (format nil "~s" dired-closed))
         (check "重开 dired 仍能挂上并选择条目"
                (and dired-reopened (first dired-reopened) (second dired-reopened))
                (format nil "~s" dired-reopened))))
     (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree (uiop:ensure-directory-pathname *dir*)
                                             :validate t)))

(format t "~&@@@ 详情宿主探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
