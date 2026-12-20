;;; ER2.2 探针：buffer 条件与保存 restart。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-buffer-conditions.lisp
;;;
;;; 规则：模型层只 signal（只读、磁盘更新），命令层提供 save-anyway 与
;;; reload-from-disk 两个 restart；save-anyway 保留缓冲区改动并覆盖磁盘，
;;; reload-from-disk 只返回 :reload-from-disk（重读由命令层负责）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.file-io" :silent t)
  (ql:quickload "eikonal.buffer-storage" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun text-buffer (text)
  (let ((buffer (eikonal.buffer:make-empty-text-buffer)))
    (eikonal.document:document-insert
     buffer (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run text)))
    buffer))

;;; --- 1. 只读缓冲区 ----------------------------------------------------------

(let ((buffer (text-buffer "abc")))
  (setf (eikonal.buffer:buffer-read-only-p buffer) t)
  (let ((condition (handler-case
                       (eikonal.buffer:check-buffer-writable buffer)
                     (error (c) c))))
    (check "只读缓冲区的写入信号 buffer-read-only-error"
           (typep condition 'eikonal.buffer:buffer-read-only-error))
    (check "条件带 buffer 与 operation 字段"
           (and (eq buffer (eikonal.buffer:buffer-read-only-error-buffer condition))
                (eq 'eikonal.buffer:check-buffer-writable
                    (eikonal.buffer:buffer-read-only-error-operation condition))))))

;;; --- 2. 磁盘比缓冲区新：save-anyway 覆盖磁盘 --------------------------------

(let* ((path (merge-pathnames (format nil "eikonal-er2-~a.txt" (random 1000000))
                              (uiop:temporary-directory)))
       (buffer (text-buffer "buffer text")))
  (setf (eikonal.buffer:buffer-filepath buffer) path)
  (eikonal.file-io:document-save buffer)
  (sleep 1.1)
  ;; 外部修改磁盘，使磁盘时间比缓冲区记录的保存时间新。
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "external text" out))
  (let ((condition (handler-case (eikonal.file-io:document-save buffer)
                     (error (c) c))))
    (check "外部修改后保存信号 buffer-stale-error"
           (typep condition 'eikonal.buffer:buffer-stale-error)))
  (handler-bind ((eikonal.buffer:buffer-stale-error
                   (lambda (condition)
                     (declare (ignore condition))
                     (invoke-restart 'eikonal.file-io::save-anyway))))
    (eikonal.file-io:call-with-save-restarts
     buffer (lambda (&key force)
              (declare (ignore force))
              (eikonal.file-io:document-save buffer))))
  (check "save-anyway 保留缓冲区内容并覆盖磁盘"
         (string= "buffer text"
                  (with-open-file (in path :direction :input)
                    (let ((text (make-string (file-length in))))
                      (read-sequence text in)
                      text))))
  (delete-file path))

;;; --- 2b. 生产路径：DOCUMENT-SAVE 自己建立 restart -----------------------------
;;;
;;; 2 里包了一层 CALL-WITH-SAVE-RESTARTS，所以只证明了 restart 存在。命令层直接
;;; 调 DOCUMENT-SAVE 时也得能恢复，否则这两个 restart 只在测试里活着
;;; （2026-12-09 的审查结论）。

(let* ((path (merge-pathnames (format nil "eikonal-er2-~a.txt" (random 1000000))
                              (uiop:temporary-directory)))
       (buffer (text-buffer "direct text")))
  (setf (eikonal.buffer:buffer-filepath buffer) path)
  (eikonal.file-io:document-save buffer)
  (sleep 1.1)
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "external text" out))
  (let ((stale nil)
        (failure nil))
    (handler-case
        (handler-bind ((eikonal.buffer:buffer-stale-error
                         (lambda (condition)
                           (setf stale condition)
                           (invoke-restart 'eikonal.file-io::save-anyway))))
          (eikonal.file-io:document-save buffer))
      (error (c) (setf failure c)))
    (check "document-save 直接调用也建立了 save-anyway restart"
           (and (typep stale 'eikonal.buffer:buffer-stale-error)
                (null failure))
           (format nil "stale=~a failure=~a" stale failure)))
  (check "直接 save-anyway 覆盖了磁盘"
         (string= "direct text"
                  (with-open-file (in path :direction :input)
                    (let ((text (make-string (file-length in))))
                      (read-sequence text in)
                      text))))
  (delete-file path))

;;; --- 3. 磁盘比缓冲区新：reload-from-disk 返回指令 ----------------------------

(let* ((path (merge-pathnames (format nil "eikonal-er2-~a.txt" (random 1000000))
                              (uiop:temporary-directory)))
       (buffer (text-buffer "keep me")))
  (setf (eikonal.buffer:buffer-filepath buffer) path)
  (eikonal.file-io:document-save buffer)
  (sleep 1.1)
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "external text" out))
  (let ((result
          (handler-bind ((eikonal.buffer:buffer-stale-error
                           (lambda (condition)
                             (declare (ignore condition))
                             (invoke-restart 'eikonal.file-io::reload-from-disk))))
            (eikonal.file-io:call-with-save-restarts
             buffer (lambda (&key force)
                      (declare (ignore force))
                      (eikonal.file-io:document-save buffer))))))
    (check "reload-from-disk 返回 :reload-from-disk"
           (eq :reload-from-disk result))
    (check "reload-from-disk 不丢缓冲区内容"
           (string= "keep me" (eikonal.document:document-plain-text buffer))))
  (delete-file path))

;;; --- 4. 从未保存过的路径已存在：save-conflict ------------------------------

(let* ((path (merge-pathnames (format nil "eikonal-er2-~a.txt" (random 1000000))
                              (uiop:temporary-directory)))
       (buffer (text-buffer "mine")))
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "someone else" out))
  (let ((condition (handler-case (eikonal.file-io:document-save buffer path)
                     (error (c) c))))
    (check "保存到已有文件但本缓冲区从未写过它：save-conflict"
           (typep condition 'eikonal.buffer:save-conflict)))
  (delete-file path))

(report-audit :label "buffer 条件")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
