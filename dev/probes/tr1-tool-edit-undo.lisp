;;; TR1 轨迹三（headless 切片）：编辑器桥的 EDITOR-EDIT 改 buffer → revision/
;;; undo 归属 → 一次 undo 回原状。
;;;
;;;   sbcl --non-interactive --load dev/probes/tr1-tool-edit-undo.lisp
;;;
;;; 走的是模型工具（editor-edit）背后的同一个 EIKONAL.CHAT:EDITOR-EDIT，因此
;;; revision CAS、单事务单撤销条目与 bridge 的拒绝码都在路径上。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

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

(defparameter *dir* (merge-pathnames "eikonal-tr1-tool-edit/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "note.txt" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string "hello world" out))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal tr1 tool edit"))

(defun document-text (document)
  (eikonal.document:document-plain-text document))

(defun main-surface-document ()
  (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
         (session (and surface (eikonal.editor.api:document-surface-session surface))))
    (values (and session (eikonal.editor.api:session-document session))
            session)))

(defun run-trace ()
  (check "离屏 frame 起来了"
         (and (wait-until (lambda () (and *frame*
                                          (eikonal.editor.api:editor-window *frame*))))
              (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
  (sleep 0.3)
  ;; 直接 make-editor-frame 不会经过 EIKONAL 启动函数安装编辑器桥；探针自己装
  ;; 同一只桥（eikonal 启动路径里的 editor-bridge-for-frame）。
  (setf eikonal.chat:*editor-bridge*
        (eikonal.editor.base::editor-bridge-for-frame *frame*))
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring *path*)))
  (sleep 0.3)
  (multiple-value-bind (document session) (main-surface-document)
    (check "找得到打开的文本缓冲区"
           (and document (equal "hello world" (document-text document))))
    (check "窗口提供了编辑器桥" (eikonal.chat::editor-bridge-active-p))
    (check "桥带 EDIT 能力"
           (let ((bridge (eikonal.chat::editor-bridge-for-session session)))
             (and bridge (not (null (eikonal.chat::editor-bridge-edit bridge))))))
    (let* ((revision (eikonal.document:document-revision document))
           (undo-before (eikonal.document:document-undo-depth document))
           (result (eikonal.chat:editor-edit
                    (namestring *path*) revision
                    (list (list :op :replace_text :old "world" :new "module"))
                    session)))
      (check "EDITOR-EDIT 一次调用成功"
             (and (eq :document (getf result :target))
                  (= (1+ revision) (getf result :revision-after))))
      (check "结果带 :undo-count 1（一次调用一个撤销条目）"
             (= 1 (getf result :undo-count)))
      (check "正文已改"
             (equal "hello module" (document-text document)))
      (check "undo 深度 +1"
             (= (1+ undo-before)
                (eikonal.document:document-undo-depth document)))
      ;; 陈旧的 revision 必须被拒，且正文不变。
      (let ((condition (handler-case
                           (progn
                             (eikonal.chat:editor-edit
                              (namestring *path*) revision
                              (list (list :op :replace_text :old "module" :new "x"))
                              session)
                             nil)
                         (error (caught) caught))))
        (check "陈旧 revision 被拒（DOCUMENT_CHANGED）"
               (and (typep condition 'eikonal.editor.platform:editor-edit-error)
                    (string= "DOCUMENT_CHANGED"
                             (eikonal.editor.platform:editor-edit-error-code condition)))
               (and condition (princ-to-string condition))))
      (check "被拒后正文不变"
             (equal "hello module" (document-text document)))
      (eikonal.document:document-undo document)
      (check "一次 undo 回到原正文"
             (equal "hello world" (document-text document))))))

(let ((ok (handler-case (progn (run-trace) t)
            (error (condition)
              (format t "~&@@@ 失败 未捕获：~a~%" condition)
              nil))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t))
  (format t "~&@@@ TR1 工具改 buffer：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (uiop:quit (if (and ok (zerop *failures*)) 0 1)))
