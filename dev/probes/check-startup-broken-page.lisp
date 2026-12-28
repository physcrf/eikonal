;;; check-startup-broken-page.lisp --- 启动打开坏 .eikon（冲突标记/缺页头）时编辑面板
;;; 必须显示盘上的源码，不能是一块 0 节点的空缓冲区。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-startup-broken-page.lisp
;;;
;;; 用户 2026-12-28：「现在编辑面板显示空白」。盘上的 derivations.eikon 被 git 冲突标记
;;; 弄坏（第一行 `<<<<<<< HEAD`，缺 preamble），启动路 MAKE-STARTUP-MAIN-SESSION 的
;;; .eikon reader 报 PAGE-PREAMBLE-MISSING；兜底 MAKE-FILE-BUFFER 又按后缀进同一个
;;; reader 再失败，最后落到 scratch，留下一块 0 节点的空缓冲区（连光标位置 0:0 都不是
;;; 节点边界，画不出任何东西）。
;;;
;;; 契约：走真实启动路（EIKONAL_OPEN_FILE → MAKE-STARTUP-MAIN-SESSION → frame），主编辑
;;; 区的 document 有节点，正文是盘上那份纯文本（能看到冲突标记），并且只读。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-state*
  (merge-pathnames "eikonal-broken-page-probe-state/" (uiop:temporary-directory)))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *probe-state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defun on-frame (fn)
  (eikonal.editor.platform::editor-call-on-frame *frame* fn))

(defun node-count (doc)
  (let ((fn (and doc (fdefinition (find-symbol "DOCUMENT-NODE-COUNT" "EIKONAL.DOCUMENT")))))
    (if fn (funcall fn doc) -1)))

(defun probe-pane-text ()
  (on-frame
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (eikonal.editor.surface:document-surface-session pane))
            (doc (and session (eikonal.base:session-document session))))
       (list :doc-kind (and doc (type-of doc))
             :read-only (and doc (eikonal.base:buffer-read-only-p doc))
             :nodes (node-count doc)
             :text (or (and doc (eikonal.base:buffer-text doc)) ""))))))

(unwind-protect
     (let ((page (merge-pathnames "broken-page.eikon" *probe-state*)))
       (ensure-directories-exist page)
       (with-open-file (out page :direction :output :if-exists :supersede
                                 :if-does-not-exist :create :external-format :utf-8)
         (write-string (format nil "<<<<<<< HEAD~%(preamble :version 1 :requires () :title \"Conflict\")~%(document \"ours\")~%=======~%(document \"theirs\")~%>>>>>>> abc123~%") out))
       (setf (uiop:getenv "EIKONAL_OPEN_FILE") (namestring page))
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "broken page startup probe"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       ;; 等启动 session 装进主编辑区并画出第一帧。
       (sleep 0.6)
       (let ((info (probe-pane-text)))
         (format t "~&@@@ 参考：doc=~s read-only=~s nodes=~s chars=~d~%"
                 (getf info :doc-kind) (getf info :read-only) (getf info :nodes)
                 (length (getf info :text)))
         (check "坏页面不会只剩一块 0 节点的空缓冲区"
                (plusp (getf info :nodes))
                (format nil "nodes=~s chars=~d" (getf info :nodes)
                        (length (getf info :text))))
         (check "面板里是盘上的源码（看得到冲突标记）"
                (and (search "<<<<<<< HEAD" (getf info :text)) t)
                (format nil "chars=~d head=~s" (length (getf info :text))
                        (subseq (getf info :text) 0 (min 20 (length (getf info :text))))))
         (check "兜底按纯文本只读打开"
                (eq t (getf info :read-only))
                (format nil "read-only=~s" (getf info :read-only)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *probe-state* :validate t)))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BROKEN-PAGE-START-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BROKEN-PAGE-START-FAILED~%") (uiop:quit 1)))
