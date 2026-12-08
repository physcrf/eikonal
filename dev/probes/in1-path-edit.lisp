;;; IN1.3 探针（第一片）：EDITOR-EDIT 接受 path 坐标。
;;;
;;;   sbcl --non-interactive --load dev/probes/in1-path-edit.lisp
;;;
;;; `(:path #(node) :offset n)` 是文档协议的公开坐标；根级 path 与 `(node . n)`
;;; 等价。块内（多段 path）目前仍被 text-buffer 拒绝——DP1.3 判定不开块内
;;; insert/delete，这里断言拒绝码而不是假装支持。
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

(defparameter *dir* (merge-pathnames "eikonal-in1-path/" (uiop:temporary-directory)))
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
   :name "eikonal in1 path"))

(defun buffer-document ()
  (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
         (session (and surface (eikonal.editor.api:document-surface-session surface))))
    (values (and session (eikonal.editor.api:session-document session)) session)))

(defun run-trace ()
  (check "离屏 frame 起来了"
         (and (wait-until (lambda () (and *frame*
                                          (eikonal.editor.api:editor-window *frame*))))
              (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
  (sleep 0.3)
  (setf eikonal.chat:*editor-bridge*
        (eikonal.editor.base::editor-bridge-for-frame *frame*))
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring *path*)))
  (sleep 0.3)
  (multiple-value-bind (document session) (buffer-document)
    (check "打开缓冲区" (and document (equal "hello world" (eikonal.document:document-plain-text document))))
    (let* ((revision (eikonal.document:document-revision document))
           (result (eikonal.chat:editor-edit
                    (namestring *path*) revision
                    (list (list :op :insert :at (list :path #(0) :offset 5) :text ","))
                    session)))
      (check "根级 path 插入成功"
             (and (eq :document (getf result :target))
                  (equal "hello, world" (eikonal.document:document-plain-text document)))))
    (let* ((revision (eikonal.document:document-revision document))
           (result (eikonal.chat:editor-edit
                    (namestring *path*) revision
                    (list (list :op :insert :at (list :path #(0) :offset 12) :text "!"))
                    session)))
      (check "第二个根级 path 插入成功"
             (and (eq :document (getf result :target))
                  (equal "hello, world!" (eikonal.document:document-plain-text document)))))
    ;; 块内坐标：text-buffer 的注解投影只表达根级，块内 edit 仍被拒。
    (let* ((revision (eikonal.document:document-revision document))
           (condition (handler-case
                          (progn
                            (eikonal.chat:editor-edit
                             (namestring *path*) revision
                             (list (list :op :insert :at (list :path #(0 0) :offset 0) :text "X"))
                             session)
                            nil)
                        (error (caught) caught))))
      (check "块内 path 被明确拒绝"
             (and (typep condition 'eikonal.editor.platform:editor-edit-error)
                  (member (eikonal.editor.platform:editor-edit-error-code condition)
                          '("INVALID_RANGE" "DOCUMENT_CHANGED" "OBJECT_IN_RANGE")
                          :test #'string=))
             (and condition (princ-to-string condition))))
    (check "被拒后正文不变"
           (equal "hello, world!" (eikonal.document:document-plain-text document)))))

(let ((ok (handler-case (progn (run-trace) t)
            (error (condition)
              (format t "~&@@@ 失败 未捕获：~a~%" condition)
              nil))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t))
  (format t "~&@@@ IN1 path 编辑：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (uiop:quit (if (and ok (zerop *failures*)) 0 1)))
