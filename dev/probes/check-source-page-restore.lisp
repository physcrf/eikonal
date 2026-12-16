;;; check-source-page-restore.lisp --- agent 改源码后，用户眼前那一页要还回来。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-source-page-restore.lisp
;;;
;;; 2026-12-15 用户报「eikonal 在思考的时候突然卡住，并在编辑面板打开源代码」：
;;; LISP-SOURCE-REPLACE-FORM 打开未打开的源文件会把当前页切走；旧实现只记
;;; CURRENT-BUFFER，`.md` / `.eikon` 这类 tree document 页记成 NIL，写完不还原。
;;; 本探针验证 tree document 页与普通缓冲区页两种当前页都会还原。
;;;
;;; Provides no GUI frames in the live window: offscreen frame only.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring
       (merge-pathnames (format nil "eikonal-page-restore-~d/"
                                (get-universal-time))
                        (uiop:temporary-directory))))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *state* (uiop:ensure-directory-pathname
                       (uiop:getenv "EIKONAL_STATE_DIR")))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

(defun write-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out))
  path)

(defparameter *page-md*
  (write-text (merge-pathnames "page.md" *state*)
              ;; tree document 模式挂在 canonical Markdown 上；非 canonical 会走
              ;; markdown-source-mode（缓冲区页），测不到 tree document 分支。
              (eikonal.markdown:markdown-canonical-serialize
               "# Keep this page~%~%Body.~%")))
(defparameter *page-buffer* (write-text (merge-pathnames "page.txt" *state*)
                                        "keep this buffer\n"))
(defparameter *target-lisp* (merge-pathnames "target.lisp" *state*))
(write-text *target-lisp* "(in-package #:cl-user)
(defun page-restore-target () :before)
")
(defparameter *target-2* (merge-pathnames "target2.lisp" *state*))
(write-text *target-2* "(in-package #:cl-user)
(defun page-restore-target-2 () :before)
")

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal page restore probe"))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 15))

(defun main-page ()
  (on-frame
   (lambda ()
     (let* ((eikonal.clim:*application-frame* *frame*)
            (pane (eikonal.editor.api:frame-main-surface-pane *frame*))
            (session (and pane (eikonal.editor.api:document-surface-session pane)))
            (document (and session (eikonal.editor.api:session-document session))))
       (list :session session
             :document document
             :buffer (and (typep document 'eikonal.base:buffer) document)
             :chat (eikonal.editor.base:frame-chat-session *frame*))))))

(defun replace-form-in (path new-text)
  (on-frame
   (lambda ()
     (let* ((eikonal.clim:*application-frame* *frame*)
            (outline (eikonal.editor.platform:lisp-source-outline
                      (namestring path) *frame*))
            (revision (getf outline :revision))
            (form (find (if (string= (file-namestring path) "target2.lisp")
                            "PAGE-RESTORE-TARGET-2"
                            "PAGE-RESTORE-TARGET")
                        (getf outline :forms)
                        :key (lambda (row) (getf row :name))
                        :test #'string-equal)))
       (check (format nil "outline 找到 ~a" (file-namestring path))
              (not (null form)))
       (when form
         (eikonal.editor.platform:lisp-source-replace-form
          (namestring path) new-text
          :index-number (getf form :index) :revision revision
          :save t :frame *frame*))))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors
                                            (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)

       ;; --- tree document 页（.md）--------------------------------------------
       (on-frame (lambda ()
                   (let ((eikonal.clim:*application-frame* *frame*))
                     (eikonal.editor.api:open-path (namestring *page-md*)))))
       (let* ((page (main-page))
              (tree (getf page :document))
              (chat (getf page :chat)))
         (check "当前页是 tree document（.md）"
                (typep tree 'eikonal.base:tree-document))
         (let ((result (replace-form-in
                        *target-lisp*
                        "(defun page-restore-target () :after)")))
           (check "未打开的 .lisp 已被替换并保存"
                  (and result
                       (eq :ok (getf result :status))
                       (search ":after"
                               (uiop:read-file-string *target-lisp*)))))
         (let ((after (main-page)))
           (check "改源码后仍停在 .md 页，而不是源代码缓冲区"
                  (and (eq (getf after :document) tree)
                       (typep (getf after :document) 'eikonal.base:tree-document))
                  (format nil "document=~s buffer=~s"
                          (type-of (getf after :document))
                          (getf after :buffer)))
           (check "改源码时聊天面板没有被切到源文件工作区的会话"
                  (eq (getf after :chat) chat)
                  (format nil "before=~s after=~s" chat (getf after :chat)))))

       ;; --- 普通缓冲区页 -------------------------------------------------------
       (on-frame (lambda ()
                   (let ((eikonal.clim:*application-frame* *frame*))
                     (eikonal.editor.api:open-path (namestring *page-buffer*)))))
       (let* ((page (main-page))
              (buffer (getf page :document)))
         (check "当前页是普通缓冲区"
                (typep buffer 'eikonal.base:buffer))
         (replace-form-in *target-2*
                          "(defun page-restore-target-2 () :after)")
         (let ((after (main-page)))
           (check "改源码后仍停在原缓冲区页"
                  (eq (getf after :document) buffer)
                  (format nil "document=~s buffer=~s"
                          (type-of (getf after :document))
                          (getf after :buffer))))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(format t "~&@@@ 源码页还原：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
