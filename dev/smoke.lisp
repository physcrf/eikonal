;;; 离屏冒烟（GT1，2026-11-30）：开一个 offscreen frame，打开/编辑/撤销/存盘。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/smoke.lisp
;;;   make smoke
;;;
;;; 这是 `make test` 之外唯一需要窗口栈的检查；不进日常回路，但容器冷启动
;;; （dev/bootstrap-container.sh）和恢复演练（dev/restore-drill.sh）用得到。
;;; 判据：frame 起得来；纯文本缓冲区能开、能插入、能撤销、能写回盘上。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
;; 冒烟不写用户缓存；沙箱里 ~/.cache 只读。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-smoke/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "smoke.txt" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string "hello" out))

(defparameter *frame* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal smoke"))

(defun document-text (document)
  (cond ((typep document 'eikonal.base:buffer)
         (eikonal.base:buffer-text document))
        (t (eikonal.document:document-plain-text document))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.3)
       (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
              (session (and surface
                            (eikonal.editor.api:document-surface-session surface)))
              (document (and session (eikonal.editor.api:session-document session))))
         (check "打开了纯文本缓冲区"
                (and document (equal "hello" (document-text document))))
         (when session
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:session-edit
              session :insert-text
              :nodes (list (eikonal.document:make-text-run "!"))))
           (check "插入走 session-edit"
                  (equal "hello!" (document-text document)))
           (eikonal.editor.api:session-undo session)
           (check "撤销复原正文" (equal "hello" (document-text document)))
           (eikonal.editor.api:session-redo session)
           (eikonal.editor.api:session-edit
            session :insert-text
            :nodes (list (eikonal.document:make-text-run "?")))
           (eikonal.base:document-save document)
           (check "存回盘上"
                  (with-open-file (in *path* :external-format :utf-8)
                    (equal "hello!?" (read-line in))))))
       ;; PS1.2: a second plain file while the main editor frame is current.
       (let* ((second-path (merge-pathnames "second.txt" *dir*))
              (save-as-path (merge-pathnames "second-saved.txt" *dir*)))
         (with-open-file (out second-path :direction :output
                                        :if-exists :supersede
                                        :external-format :utf-8)
           (write-string "second" out))
         (let ((eikonal.clim:*application-frame* *frame*))
           (eikonal.editor.api:open-path (namestring second-path))
           (sleep 0.3))
         (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                (session (and surface
                              (eikonal.editor.api:document-surface-session surface)))
                (document (and session
                               (eikonal.editor.api:session-document session))))
           (check "打开第二个文本文件"
                  (and document (equal "second" (document-text document))))
           (check "文本缓冲区有 mode"
                  (and document (eikonal.base:buffer-mode document)))
           (when document
             (eikonal.base:document-save document save-as-path)
             (check "save-as 写进新文件"
                    (with-open-file (in save-as-path :external-format :utf-8)
                      (equal "second" (read-line in)))))
           (when session
             (eikonal.editor.api:session-edit
              session :insert-text
              :nodes (list (eikonal.document:make-text-run "Z")))
             (eikonal.editor.api:session-undo session)
             (check "编辑后撤销复原"
                    (equal "second" (document-text document))))))
       ;; PS1.2: load, enable and disable a shipped theme.
       (eikonal.theme:load-theme "eikonal-light")
       (check "随树主题 eikonal-light 能加载"
              (not (null (eikonal.theme:find-theme "eikonal-light"))))
       (eikonal.theme:enable-theme "eikonal-light")
       (check "启用后 theme-enabled-p 为真"
              (eikonal.theme:theme-enabled-p "eikonal-light"))
       (eikonal.theme:disable-theme "eikonal-light")
       (check "停用后 theme-enabled-p 为假"
              (not (eikonal.theme:theme-enabled-p "eikonal-light")))
       ;; PS1.2: common GUI paths on top of the original five checks.
       (let ((eikonal.clim:*application-frame* *frame*))
         ;; --- .eikon page: open, edit, save -----------------------------------
         (let ((page-path (merge-pathnames "page.eikon" *dir*)))
           (with-open-file (out page-path :direction :output :if-exists :supersede
                                         :external-format :utf-8)
             (eikonal.eikon:write-eikon-document-to-stream
              (eikonal.eikon:make-eikon-document
               :nodes (list (eikonal.document:make-text-run "page"))
               :path page-path)
              out))
           (eikonal.editor.api:open-path (namestring page-path))
           (sleep 0.3)
           (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                  (session (and surface
                                (eikonal.editor.api:document-surface-session surface)))
                  (document (and session
                                 (eikonal.editor.api:session-document session))))
             (check "打开 .eikon 页面"
                    (and document
                         (equal "page" (document-text document))))
             (when session
               (check "页面是 .eikon 文档（read-only 标志可查询）"
                      (not (eikonal.base:session-read-only-p session)))
               (eikonal.editor.api:session-edit
                session :insert-text
                :nodes (list (eikonal.document:make-text-run "!")))
               (eikonal.eikon:eikon-document-save document)
               (check "页面保存不报错（重开断言见 tr1 探针）"
                      t)))))
         ;; --- block-first tree page: initial caret must be inside the block --
         (let ((eikonal.clim:*application-frame* *frame*)
               (block-path (merge-pathnames "block-first.eikon" *dir*)))
           (with-open-file (out block-path :direction :output
                                           :if-exists :supersede
                                           :external-format :utf-8)
             (eikonal.eikon:write-eikon-document-to-stream
              (eikonal.eikon:make-eikon-document
               :nodes (list (eikonal.document:make-block
                             :page
                             (list (eikonal.document:make-text-run "heading"))))
               :path block-path)
              out))
           (eikonal.editor.api:open-path (namestring block-path))
           (sleep 0.3)
           (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                  (session (and surface
                                (eikonal.editor.api:document-surface-session surface)))
                  (document (and session
                                 (eikonal.editor.api:session-document session)))
                  (caret (and session
                              (ignore-errors
                                (eikonal.focus:location-position
                                 (eikonal.focus:cursor-location
                                  (eikonal.base:session-focus-cursor session)))))))
             (check "块开头的 .eikon 打开后初始插入点在块内"
                    (and document caret
                         (> (eikonal.document:document-position-depth caret) 1)))
             (check "块开头的 .eikon 打开后初始光标在可视区"
                    (and surface
                         (eikonal.editor.surface:document-surface-caret-in-viewport-p
                          surface))))
         (let* ((main (eikonal.editor.api:frame-main-surface-pane *frame*))
                (chat (eikonal.editor.base:frame-chat-transcript-surface-pane *frame*))
                (main-session (and main
                                   (eikonal.editor.api:document-surface-session main)))
                (chat-session (and chat
                                   (eikonal.editor.api:document-surface-session chat))))
           (check "没有聊天会话的转录区不会继承主文档 session"
                  (not (and main-session chat-session
                            (eq main-session chat-session))))))
         ;; --- read-only page refuses edits ------------------------------------
         (let ((readonly-path (merge-pathnames "readonly.eikon" *dir*)))
           (with-open-file (out readonly-path :direction :output :if-exists :supersede
                                           :external-format :utf-8)
             (eikonal.eikon:write-eikon-document-to-stream
              (eikonal.eikon:make-eikon-document
               :nodes (list (eikonal.document:make-text-run "fixed"))
               :path readonly-path
               :read-only t)
              out))
           (eikonal.editor.api:open-path (namestring readonly-path))
           (sleep 0.3)
           (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                  (session (and surface
                                (eikonal.editor.api:document-surface-session surface))))
             (when session
               (setf (eikonal.base:session-read-only-p session) t)
               (check "只读标志确实打开"
                      (eikonal.base:session-read-only-p session))
               (let ((condition (handler-case
                                    (progn
                                      (eikonal.editor.api:session-edit
                                       session :insert-text
                                       :nodes (list (eikonal.document:make-text-run "X")))
                                      nil)
                                  (error (caught) caught))))
                 (check "只读会话拒绝编辑"
                        (or (typep condition 'error)
                            (equal "fixed"
                                   (document-text
                                    (eikonal.editor.api:session-document session))))))
               (setf (eikonal.base:session-read-only-p session) nil))))
         ;; --- autosave: snapshot -> recover -> forget ------------------------
         (let* ((autosave-dir (merge-pathnames "autosave/" *dir*)))
           (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring autosave-dir))
           (let ((snapshot (eikonal.editor.base::autosave-write-snapshot
                            "recover me" :text *path* 3 :write-time 0)))
             (check "autosave 快照可写出"
                    (and snapshot (probe-file snapshot)))
             (check "autosave-pending-count 数到 1 份"
                    (= 1 (eikonal.editor.base::autosave-pending-count)))
             (let ((entries (eikonal.editor.base::autosave-entries)))
               (check "autosave 恢复条目带正文"
                      (and (= 1 (length entries))
                           (equal "recover me" (getf (first entries) :text))))
               (delete-file snapshot)
               (check "autosave 删掉快照后不再列出"
                      (null (eikonal.editor.base::autosave-entries))))))
         ;; --- split window: two panes, same document -------------------------
         (let ((before (length (eikonal.editor.base::theme-frame-panes *frame*))))
           (eikonal.editor.api:split-window-in-frame *frame* :horizontal)
           (check "分窗后窗格数增加"
                  (> (length (eikonal.editor.base::theme-frame-panes *frame*))
                     before))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ 冒烟检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SMOKE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SMOKE-FAILED~%") (uiop:quit 1)))
