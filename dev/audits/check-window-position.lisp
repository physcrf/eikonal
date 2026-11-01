;;; 审计：窗口位置落盘（window-position.lisp）。
;;;
;;;   sbcl --non-interactive --load check-window-position.lisp
;;;
;;; 覆盖：读写 round-trip、原子替换后没有 .tmp 残留、坏文件读成 NIL、空位置不落盘。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 用独立状态目录，别碰真实 ~/.eikonal.d。
(require :sb-posix)
(let* ((root (merge-pathnames
              (format nil "eikonal-window-position-~d/" (random 1000000))
              (uiop:temporary-directory)))
       (old (uiop:getenv "EIKONAL_STATE_DIR")))
  (ensure-directories-exist root)
  (sb-posix:setenv "EIKONAL_STATE_DIR" (namestring root) 1)
  (unwind-protect
       (let ((path (eikonal.editor.base::window-position-pathname)))
         (when (probe-file path) (delete-file path))
         (check "窗口位置：写入成功"
                (eikonal.editor.base::write-window-position '(10 20)))
         (check "窗口位置：读回 X/Y"
                (equal (eikonal.editor.base::read-window-position) '(10 20)))
         (check "窗口位置：写完后没有 .tmp 残留"
                (null (directory (merge-pathnames "*.tmp" root))))
         (check "窗口位置：保存当前未变化的位置不写"
                (null (eikonal.editor.base::save-window-position)))
         (with-open-file (out path :direction :output :if-exists :supersede
                                   :external-format :utf-8)
           (write-string "(:x \"bad\" :y 20)" out))
         (check "窗口位置：坏文件读成 NIL"
                (null (eikonal.editor.base::read-window-position))))
    (when old
      (sb-posix:setenv "EIKONAL_STATE_DIR" old 1))
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

(report-audit :label "窗口位置")
(if (zerop *failures*)
    (progn (format t "~&@@@ WINDOW-POSITION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WINDOW-POSITION-FAILED~%") (uiop:quit 1)))
