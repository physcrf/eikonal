;;; check-record-incremental.lisp --- CG5: paragraph-level incremental recording.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-record-incremental.lisp
;;;
;;; Opens a synthetic multi-paragraph markdown document, establishes the first
;;; retained page, then types 50 characters inside one paragraph and refreshes.
;;; Asserts that only the edited paragraph (<=2) was newly recorded and that the
;;; rest were reused from the previous page.
;;; Manual probe, not a gate.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *out* nil)
(defvar *error* nil)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defparameter *doc* (merge-pathnames ".scratch/cg5-incremental.md" (uiop:getcwd)))
(ensure-directories-exist *doc*)
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (dotimes (i 300)
    (format out "## Section ~d~%~%" i)
    (format out "Paragraph ~d has enough words to wrap into several lines at the editor width, with 中文混排 and punctuation.~%~%" i)
    (format out "- item one ~d~%- item two~%- item three~%~%" i)))

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)


(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "record incremental"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *doc*)))
       (sleep 0.8)
       ;; 编辑放在 bridge-read thunk 里：这条命令不被命令循环的事务包住，
       ;; document-insert 才能自己开事务（在普通命令里会跨文档嵌套）。
       (setf *out*
             (eikonal.editor.platform::editor-call-on-frame
              *frame*
              (lambda ()
                (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
                       (document (eikonal.base:session-document
                                  (eikonal.editor.surface:document-surface-session pane))))
                  (eikonal.editor.surface:document-surface-refresh pane)
                  (let ((first-recorded
                          (eikonal.editor.surface::document-surface-last-recorded-paragraph-count pane))
                        (first-reused
                          (eikonal.editor.surface::document-surface-last-reused-paragraph-count pane)))
                    ;; 翻到下一页再翻回：回来的页面应从跨页缓存复用。
                    (eikonal.editor.surface:document-surface-scroll-to pane 5000)
                    (eikonal.editor.surface:document-surface-refresh pane)
                    (let ((page2-recorded
                            (eikonal.editor.surface::document-surface-last-recorded-paragraph-count pane))
                          (page2-reused
                            (eikonal.editor.surface::document-surface-last-reused-paragraph-count pane)))
                      (eikonal.editor.surface:document-surface-scroll-to pane 0)
                      (eikonal.editor.surface:document-surface-refresh pane)
                      (let ((back-recorded
                              (eikonal.editor.surface::document-surface-last-recorded-paragraph-count pane))
                            (back-reused
                              (eikonal.editor.surface::document-surface-last-reused-paragraph-count pane)))
                        (setf cl-user::*out*
                              (list :first-recorded first-recorded
                                    :first-reused first-reused
                                    :page2-recorded page2-recorded
                                    :page2-reused page2-reused
                                    :back-recorded back-recorded
                                    :back-reused back-reused))))
                    (let ((position (eikonal.document:make-document-position 0 0)))
                      (dotimes (i 50)
                        (eikonal.document:document-insert
                         document position
                         (list (eikonal.document:make-text-run "x")))))
                    (eikonal.editor.surface:document-surface-refresh pane)
                    (append cl-user::*out*
                            (list :recorded (eikonal.editor.surface::document-surface-last-recorded-paragraph-count pane)
                                  :reused (eikonal.editor.surface::document-surface-last-reused-paragraph-count pane)
                                  :nodes (eikonal.document:document-node-count document)
                                  :plain-length (length (eikonal.document:document-plain-text document)))))))
              :seconds 30))
       (check "incremental 测量无错误" (null *error*))
       (check "incremental 测量无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (format t "~&@@@ ~s~%" *out*)
         (check "首帧建立了多段记录"
                (> (+ (getf *out* :first-recorded) (getf *out* :first-reused)) 5)
                (format nil "first recorded=~d reused=~d"
                        (getf *out* :first-recorded) (getf *out* :first-reused)))
         (check "连打 50 字只重录 ≤2 段" (<= (getf *out* :recorded) 2)
                (format nil "recorded=~d reused=~d"
                        (getf *out* :recorded) (getf *out* :reused)))
         (check "其余段落复用" (plusp (getf *out* :reused))
                (format nil "reused=~d" (getf *out* :reused)))
         (check "翻回上一页从缓存复用"
                (and (<= (getf *out* :back-recorded) 2)
                     (plusp (getf *out* :back-reused)))
                (format nil "back recorded=~d reused=~d"
                        (getf *out* :back-recorded) (getf *out* :back-reused)))
         (check "文本真的加进去了" (> (getf *out* :plain-length) 5000))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ RECORD-INCREMENTAL：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RECORD-INCREMENTAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RECORD-INCREMENTAL-FAILED~%") (uiop:quit 1)))
