;;; N5：`wiki-show-backlinks` 的离屏 frame 证据（不是用眼验收）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-wiki-backlinks-frame.lisp
;;;   make wiki-backlinks-frame
;;;
;;; 打开一个有入链的 corpus 页（topics/math/calculus）→ 调
;;; `open-wiki-backlinks` → 面板文档里有 Backlinks 标题/条数与至少一条链接；
;;; 再打开没有入链的 index 页 → 面板说“没有入链。”。全部 headless/离屏。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun checkout-root ()
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))

(defun knowledge-root ()
  (merge-pathnames "eikonal.knowledge/" 
                   (uiop:pathname-parent-directory-pathname
                    (checkout-root))))

;; wiki/RAG 的 ASDF 系统不在 editor 的依赖图里：显式 load-asd，再加载 ui。
(handler-bind ((warning #'muffle-warning))
  (asdf:load-asd (merge-pathnames "eikonal.rag/eikonal.rag.asd" (knowledge-root)))
  (asdf:load-asd (merge-pathnames "eikonal.wiki/eikonal.wiki.asd" (knowledge-root)))
  (ql:quickload "eikonal.wiki/ui" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun pane-document (frame)
  "The document shown in FRAME (editor frame or document-editor frame)."
  (or (ignore-errors (eikonal.editor.surface:document-editor-source frame))
      (let* ((surface (and frame
                           (ignore-errors
                             (eikonal.editor.api:frame-main-surface-pane frame))))
             (session (and surface
                           (ignore-errors
                             (eikonal.editor.api:document-surface-session surface)))))
        (and session (eikonal.editor.api:session-document session)))))

(defun document-text (document)
  (and document (ignore-errors (eikonal.document:document-plain-text document))))

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal wiki backlinks frame probe"))

(defun corpus-path (relative)
  (merge-pathnames relative (merge-pathnames "eikonal.wiki/corpus/" (knowledge-root))))

(defun open-corpus-page (relative)
  "Open RELATIVE and wait for its session; returns the page's document or NIL."
  (let ((path (corpus-path relative))
        (eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring path))
    (and (wait-until
          (lambda ()
            (let* ((surface (ignore-errors
                              (eikonal.editor.api:frame-main-surface-pane *frame*)))
                   (session (and surface
                                 (ignore-errors
                                   (eikonal.editor.api:document-surface-session
                                    surface))))
                   (document (and session
                                   (eikonal.editor.api:session-document session))))
              (and document
                   (equal (namestring path)
                          (ignore-errors
                            (namestring (eikonal.base:session-pathname session))))))))
         (pane-document *frame*))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       ;; 有入链的 topic 页
       (let* ((document (open-corpus-page "topics/math/calculus.eikon"))
              (page (and document
                         (let ((eikonal.clim:*application-frame* *frame*))
                           (eikonal.wiki.ui:current-wiki-page
                            (eikonal.wiki.ui::wiki-link-index)))))
              (backlinks-frame (and page
                                    (let ((eikonal.clim:*application-frame* *frame*))
                                      (eikonal.wiki.ui:open-wiki-backlinks))))
              (backlinks-document
                (and backlinks-frame
                     (wait-until (lambda ()
                                   (let ((doc (pane-document backlinks-frame)))
                                     (and doc
                                          (search "Backlinks:" (document-text doc))))))
                     (pane-document backlinks-frame)))
              (text (document-text backlinks-document)))
         (check "corpus 页能定位到 wiki page" (not (null page))
                (and page (eikonal.wiki:wiki-page-id page)))
         (check "backlinks 面板打开并显示标题" (not (null backlinks-document)))
         (check "面板显示入链条数" (and text (search "条入链" text)))
         (check "面板至少有一条可点链接（hyperlink 节点）"
                (and backlinks-document
                     (plusp (count-if
                             (lambda (node)
                               (eq (eikonal.document:node-kind node) :inline-object))
                             (eikonal.document:document-nodes backlinks-document))))))
       ;; N6：强制重扫入口（M-x wiki-reindex 的 worker）
       (let ((result (eikonal.wiki.ui::wiki-reindex-corpus)))
         (check "wiki-reindex 重扫导航 corpus"
                (and (= 888 (getf result :pages))
                     (= 3434 (getf result :links)))
                (format nil "pages=~d links=~d unresolved=~d"
                        (getf result :pages) (getf result :links)
                        (getf result :unresolved))))
       ;; 没有入链的 index 页
       (let* ((document (open-corpus-page "index.eikon"))
              (backlinks-frame (and document
                                    (let ((eikonal.clim:*application-frame* *frame*))
                                      (eikonal.wiki.ui:open-wiki-backlinks))))
              (text (and backlinks-frame
                         (wait-until (lambda ()
                                       (let ((doc (pane-document backlinks-frame)))
                                         (and doc (document-text doc)))))
                         (document-text (pane-document backlinks-frame)))))
         (check "没有入链时面板给出明确消息"
                (and text (search "没有入链。" text)))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ WIKI-BACKLINKS-FRAME-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WIKI-BACKLINKS-FRAME-FAILED~%") (uiop:quit 1)))
