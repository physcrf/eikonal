;;; 审计：tree 页面（.md / .eikon）上的 new-chat。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-composer-tree-page.lisp
;;;
;;; 用户 2026-11-19：「执行了 new-chat，没有出现新的对话窗口」——当时编辑区是一份
;;; `.md` 树文档，EDITOR-PAGE-BUFFER 是 NIL，命令原就此打住。锚点改走
;;; FRAME-CHAT-ANCHOR：tree 文档按自己的路径算。
;;;
;;; 这一段原来在 CHAT-COMPOSER-BAR 的第 7 段；那里前半段先做了大量 UI 操作，并行
;;; 门禁下 frame 线程可能正忙在 layout/redisplay，交接会 30s 超时。这里用**全新
;;; frame + 一次 frame 线程 thunk**，只验这一段（2026-11-21）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(let* ((root "/tmp/eikonal-chat-composer-tree-page-audit/")
       (root (uiop:ensure-directory-pathname root))
       (state (merge-pathnames "state/" root)))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist state)
  (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring state)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *frame* nil)

(unwind-protect
     (progn
       (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
       (eikonal.clim.sys:make-process
        (lambda () (eikonal.clim:run-frame-top-level *frame*))
        :name "composer tree page audit")
       (wait-until (lambda ()
                     (member (ignore-errors (eikonal.clim:frame-state *frame*))
                             '(:enabled :shrunk)))
                   :seconds 30)
       (let* ((subdir (merge-pathnames
                       (format nil "tree-page-~a/" (random 1000000))
                       (uiop:temporary-directory)))
              (path (merge-pathnames "notes.md" subdir)))
         (ensure-directories-exist path)
         (with-open-file (out path :direction :output :if-exists :supersede
                                 :external-format :utf-8)
           (write-string "# hi~%" out))
         (unwind-protect
              (let ((before
                      (eikonal.editor.base::editor-call-on-frame
                       *frame*
                       (lambda ()
                         (let* ((document (eikonal.base:make-tree-document :path path))
                                (session (eikonal.base:make-document-session
                                          document :backend :tree))
                                (pane (eikonal.editor.base::editor-window *frame*))
                                (anchor (eikonal.chat:chat-anchor-for-path path :file))
                                (new (eikonal.chat::make-chat-session
                                      :anchor anchor
                                      :backend (make-instance
                                                'eikonal.chat::echo-chat-backend))))
                           ;; 所有 UI 工作都在 frame 线程：开聊天列、装 tree 页面、
                           ;; 设 before 会话，再直接调命令体。
                           (eikonal.editor.base::set-chat-visible *frame* t)
                           (eikonal.editor.base::install-main-document-surface
                            *frame* pane session)
                           (setf (eikonal.editor.base::frame-chat-session *frame*) new)
                           (let ((eikonal.clim:*application-frame* *frame*))
                             (eikonal.editor.base::com-new-chat))
                           new))
                       :seconds 30)))
                (check "tree 页面 EDITOR-PAGE-BUFFER 是 NIL"
                       (null (eikonal.editor.base::editor-page-buffer *frame*)))
                (check "FRAME-CHAT-ANCHOR 从 tree 路径算出锚点"
                       (equal (eikonal.editor.base::frame-chat-anchor *frame*)
                              (eikonal.chat:chat-anchor-for-path path :file))
                       (format nil "~s" (eikonal.editor.base::frame-chat-anchor *frame*)))
                (wait-until (lambda ()
                              (not (eq (eikonal.editor.base::frame-chat-session *frame*)
                                       before)))
                            :seconds 20)
                (let ((after (eikonal.editor.base::frame-chat-session *frame*)))
                  (check "tree 文档上 new-chat 真的换了会话"
                         (and after (not (eq after before)))
                         (format nil "~s -> ~s"
                                 (and before (eikonal.chat:chat-session-id before))
                                 (and after (eikonal.chat:chat-session-id after))))
                  (check "新会话还在同一个工作区"
                         (equal (eikonal.chat:chat-session-anchor after)
                                (eikonal.chat:chat-anchor-for-path path :file))
                         (format nil "~s"
                                 (eikonal.chat:chat-session-anchor after)))))
           (ignore-errors (uiop:delete-directory-tree subdir :validate t)))))
  (when *frame*
    (ignore-errors (eikonal.clim:frame-exit *frame*))))

(report-audit :label "tree 页面 new-chat")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-COMPOSER-TREE-PAGE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-COMPOSER-TREE-PAGE-FAILED~%") (uiop:quit 1)))
