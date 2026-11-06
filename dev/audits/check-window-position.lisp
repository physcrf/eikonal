;;; 审计：窗口位置落进用户的 config.lisp（window-position.lisp）。
;;;
;;;   sbcl --non-interactive --load check-window-position.lisp
;;;
;;; 覆盖：读写 round-trip、只改窗口位置那一行（用户内容逐字保留）、重复行只留一条、
;;; 原子替换后没有 .tmp 残留、坏行读成 NIL、没有位置行时读 NIL、无变化不写、
;;; 老版本 window-position.lisp 仍能读入且迁移后删除。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun read-text (path)
  (uiop:read-file-string path :external-format :utf-8))

(defun expected-config (position)
  (format nil "(setf (uiop:getenv \"KEEP-ME\") \"yes\")~%;;; eikonal-window-position: (:x ~d :y ~d)~%"
          (first position) (second position)))

(defun write-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

;; 用独立状态目录和独立的 config.lisp，别碰真实 ~/.eikonal.d。
(require :sb-posix)
(let* ((root (merge-pathnames
              (format nil "eikonal-window-position-~d/" (random 1000000))
              (uiop:temporary-directory)))
       (config (merge-pathnames "config.lisp" root))
       (legacy (merge-pathnames "window-position.lisp" root))
       (old (uiop:getenv "EIKONAL_STATE_DIR")))
  (ensure-directories-exist root)
  (sb-posix:setenv "EIKONAL_STATE_DIR" (namestring root) 1)
  (unwind-protect
       (let ((eikonal.editor.base::*window-position-file* config))
         ;; 1. 空文件里写字、读回。
         (write-text config (format nil "(setf (uiop:getenv \"KEEP-ME\") \"yes\")~%"))
         (check "窗口位置：写入成功"
                (eikonal.editor.base::write-window-position '(10 20)))
         (check "窗口位置：读回 X/Y"
                (equal (eikonal.editor.base::read-window-position) '(10 20)))
         (check "窗口位置：用户原有内容逐字保留"
                (string= (read-text config) (expected-config '(10 20))))
         (check "窗口位置：写完后没有 .tmp 残留"
                (null (directory (merge-pathnames "*.tmp" root))))
         ;; 2. 没变化就不写（文件的 mtime/内容都不动）。
         (let ((before (file-write-date config)))
           (sleep 1)
           (check "窗口位置：保存当前未变化的位置不写"
                  (null (eikonal.editor.base::save-window-position)))
           (check "窗口位置：没变化时文件没被重写"
                  (= before (file-write-date config))))
         ;; 3. 位置变了只替换那一行，不追加第二行；config.lisp 里的密钥要求权限位别丢。
         (sb-posix:chmod (namestring config) #o600)
         (check "窗口位置：位置变了会写"
                (eikonal.editor.base::write-window-position '(30 40)))
         (check "窗口位置：改写保留 config.lisp 的权限位"
                (= #o600 (logand #o777
                                 (sb-posix:stat-mode
                                  (sb-posix:stat (namestring config))))))
         (check "窗口位置：只留一条位置行"
                (let ((count 0))
                  (with-open-file (in config)
                    (loop for line = (read-line in nil nil)
                          while line
                          when (search ";;; eikonal-window-position:" line)
                            do (incf count)))
                  (= count 1)))
         (check "窗口位置：换行后仍是用户原文 + 新位置"
                (string= (read-text config) (expected-config '(30 40))))
         ;; 4. 坏行读成 NIL。
         (write-text config (format nil ";;; eikonal-window-position: (:x \"bad\" :y 20)~%"))
         (check "窗口位置：坏行读成 NIL"
                (null (eikonal.editor.base::read-window-position)))
         ;; 5. 没有位置行、也没有老文件：读成 NIL。
         (write-text config (format nil "(setf x 1)~%"))
         (check "窗口位置：没有位置行读成 NIL"
                (null (eikonal.editor.base::read-window-position)))
         ;; 6. 老版本文件还能读；写进 config.lisp 之后删掉。
         (write-text legacy (format nil "(:X 55 :Y 66)~%"))
         (check "窗口位置：老文件仍能读入"
                (equal (eikonal.editor.base::read-window-position) '(55 66)))
         (check "窗口位置：写入 config.lisp 成功"
                (eikonal.editor.base::write-window-position '(55 66)))
         (check "窗口位置：迁移后老文件已删除"
                (null (probe-file legacy)))
         (check "窗口位置：迁移后 config.lisp 里有位置行"
                (equal (eikonal.editor.base::read-window-position) '(55 66)))
         ;; 7. 文件不存在：不挡启动，读成 NIL，首次写入会创建目录/文件。
         (let ((eikonal.editor.base::*window-position-file*
                 (merge-pathnames "fresh/config.lisp" root)))
           (check "窗口位置：没有 config.lisp 时读成 NIL"
                  (null (eikonal.editor.base::read-window-position)))
           (check "窗口位置：没有 config.lisp 时首次写入会创建"
                  (and (eikonal.editor.base::write-window-position '(1 2))
                       (equal (eikonal.editor.base::read-window-position) '(1 2))))
           (check "窗口位置：新建的 config.lisp 只有那一行且以换行结尾"
                  (string= (read-text (eikonal.editor.base::window-position-pathname))
                           (format nil ";;; eikonal-window-position: (:x 1 :y 2)~%")))))
    (when old
      (sb-posix:setenv "EIKONAL_STATE_DIR" old 1))
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

(report-audit :label "窗口位置")
(if (zerop *failures*)
    (progn (format t "~&@@@ WINDOW-POSITION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WINDOW-POSITION-FAILED~%") (uiop:quit 1)))
