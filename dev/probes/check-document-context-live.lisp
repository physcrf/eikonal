;;; check-document-context-live.lisp --- EM2 P0 live: page/selection/block queries.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-document-context-live.lisp
;;;
;;; P0 的纯格式化探针不建窗口；这里在离屏 frame 里真正打开一个 `.eikon` 页面，
;;; 设好 bridge，走 `editor-current-page` / `:selection` / `:node-at-point` 同一条
;;; 查询路径，断言上下文段拿到 [document]、光标块；用真实 SDL 键设 mark 后再断言
;;; 选区出现。它验证的是「live 查询能不能用」，不是模型回合。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-document-context-live/" (uiop:temporary-directory)))
(defparameter *page*
  (merge-pathnames "live-context.eikon" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *page*)
(with-open-file (out *page* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (format out "(preamble :version 1 :requires () :title \"Live context\")~%")
  (format out "(document \"First paragraph text.\" \"Second paragraph text.\")~%"))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun page-description ()
  (eikonal.editor.chat:editor-page-description *frame*))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "document context live"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *page*)))
       (loop repeat 600
             until (let ((page (ignore-errors (page-description))))
                     (and page (eq (getf page :kind) :document)))
             do (sleep 0.02))
       (let ((page (page-description)))
         (check "打开 .eikon 后当前页是 document"
                (and page (eq (getf page :kind) :document))
                (format nil "~s" page)))
       (setf eikonal.chat:*editor-bridge*
             (eikonal.editor.base::editor-bridge-for-frame *frame*))
       (let* ((session (eikonal.chat:make-chat-session
                        :anchor (namestring *state*)))
              (agent (gensym "AGENT-")))
         (setf (eikonal.chat.harness::chat-session-of-agent agent) session)
         ;; Let the page paint and the caret exist, then move/select with real SDL keys.
         (sleep 0.3)
         (ignore-errors
           ;; C-SPC belongs to the IME; select with Shift+Right instead.
           (eikonal.editor.platform:platform-input
            *frame* :keys "S-right S-right" :pane :editor
            :settle-ms 60 :timeout-ms 2000))
         (let ((text (eikonal.chat.harness::document-context-text
                      (list :agent agent :turn 1))))
           (format t "~&@@@ context: ~s~%" text)
           (check "live 页面进 document-context（带 revision）"
                  (and (search "Document: live-context.eikon [document] rev" text) t)
                  text)
           (check "live 光标块进了 context"
                  (and (search "Caret block:" text) t))
           (check "live 选区进了 context"
                  (and (search "Selection:" text) t)
                  text)
           (check "context 有长度上限"
                  (<= (length text) 620) (format nil "length=~d" (length text)))))
       ;; P1 live: with the bridge attached, :document must actually register the
       ;; three editor tools and still hide the harness write/execute surface.
       (let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                                      :action-space :document
                                      :config-overrides (list :provider "scenario"
                                                              :model "scenario")))
              (session (eikonal.chat:make-chat-session
                        :anchor (namestring *state*) :backend backend)))
         (unwind-protect
              (progn
                (eikonal.chat:chat-backend-open backend session)
                (eikonal.chat.harness::ensure-harness-deployment backend session :hold nil)
                (let* ((agent (gethash session
                                       (eikonal.chat.harness:harness.chat.backend.agents backend)))
                       (visible (eikonal.chat.harness::agent-visible-tool-names agent)))
                  (format t "~&@@@ document visible: ~s~%" visible)
                  (check "live :document 注册 editor/editor-act/editor-present"
                         (and (member "editor" visible :test #'string=)
                              (member "editor-act" visible :test #'string=)
                              (member "editor-present" visible :test #'string=)))
                  (check "live :document 仍藏 bash/write/edit"
                         (and (not (member "bash" visible :test #'string=))
                              (not (member "write" visible :test #'string=))
                              (not (member "edit" visible :test #'string=))))
                  (check "live :document 没有 lisp-eval"
                         (not (member "lisp-eval" visible :test #'string=)))))
           (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
           (ignore-errors (eikonal.chat:chat-backend-close backend session)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ DOCUMENT-CONTEXT-LIVE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
