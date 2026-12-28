;;; check-chat-buffer-not-found.lisp --- CF1.6 相对源码路径与未打开缓冲提示。
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-buffer-not-found.lisp
;;;
;;; 2026-12-24–28 的 18 条 BUFFER_NOT_FOUND 来自 code/... 这种项目相对路径：
;;; lisp-inspect source-form 只按进程 cwd 找，窗口 cwd 在仓库上一级时找不到。
;;; 这里把 cwd 切到工作区根，验证源文件查询/read-file 会回落到 eikonal 仓库根，
;;; 真正缺失的文件仍给出可执行的下一步（不自动打开标签页）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.editor.api") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(require :sb-posix)
(let* ((original (namestring (uiop:getcwd)))
       (workspace (namestring (eikonal.editor.platform:platform-workspace-root)))
       (root (namestring (eikonal.editor.platform:platform-eikonal-root))))
  (unwind-protect
       (progn
         (check "工作区根与 eikonal 根不同" (not (string= workspace root))
                (format nil "workspace=~a root=~a" workspace root))
         (sb-posix:chdir workspace)
         (let ((row (eikonal.editor.platform::lisp-source-outline
                     "code/document/protocol-document.lisp" nil)))
           (check "lisp-inspect source-outline 把项目相对路径回落到仓库根"
                  (and (getf row :forms)
                       (string= (namestring
                                 (uiop:probe-file*
                                  (merge-pathnames "code/document/protocol-document.lisp"
                                                   (pathname root))))
                                (getf row :path)))
                  (format nil "path=~s forms=~a" (getf row :path)
                          (length (getf row :forms)))))
         (let ((row (eikonal.editor.platform::platform-agent-query
                     :read-file
                     (list :path "code/document/protocol-document.lisp")
                     nil)))
           (check "editor read-file 也按同一项目根回落"
                  (and (eq (getf row :source) :disk)
                       (search "defgeneric" (getf row :text)))
                  (format nil "source=~s path=~s" (getf row :source)
                          (getf row :path))))
         (handler-case
             (progn
               (eikonal.editor.platform::%source-current-text
                "code/document/no-such-file-for-cf1-probe.lisp" nil)
               (check "真正缺失的源码给出下一步" nil "no error"))
           (error (condition)
             (let ((text (princ-to-string condition)))
               (check "真正缺失的源码给出下一步"
                      (and (search "BUFFER_NOT_FOUND" text)
                           (search "工作区根" text)
                           (search "lisp-inspect/lisp-source" text)
                           (search "C-x C-f" text))
                      text)))))
    (sb-posix:chdir original)))

(format t "~&@@@ CHAT-BUFFER-NOT-FOUND：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-BUFFER-NOT-FOUND-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
