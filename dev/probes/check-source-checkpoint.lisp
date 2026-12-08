;;; B6 探针：回合源码快照 + 回滚（文件级）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-source-checkpoint.lisp
;;;   make source-checkpoint
(cl:in-package #:cl-user)
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-source-checkpoint/"
                                   (uiop:temporary-directory))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))
(defun write-text (path text)
  (eikonal.file-io:call-with-atomic-output-file
   path (lambda (out) (write-string text out))))
(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 4096)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(let* ((dir (merge-pathnames "eikonal-source-checkpoint-files/"
                             (uiop:temporary-directory)))
       (a (merge-pathnames "a.lisp" dir))
       (b (merge-pathnames "b.lisp" dir)))
  (ensure-directories-exist a)
  (write-text a "(defun a () :old)\n")
  (write-text b "(defun b () :old)\n")
  (unwind-protect
       (progn
         (eikonal.editor.platform:begin-source-checkpoint-turn)
         (eikonal.editor.platform:record-source-checkpoint a)
         (eikonal.editor.platform:record-source-checkpoint b)
         (write-text a "(defun a () :new)\n")
         (write-text b "(defun b () :new)\n")
         (eikonal.editor.platform:end-source-checkpoint-turn)
         (let* ((result (eikonal.editor.platform:%revert-last-turn))
                (count (getf result :restored)))
           (check "回滚了两个文件" (= 2 count))
           (check "回滚报告 image 状态"
                  (member (getf result :image)
                          '(:no-image-change :reload-required :reloaded)
                          :test #'eq))
           (check "a 恢复旧内容" (search ":old" (read-text a)))
           (check "b 恢复旧内容" (search ":old" (read-text b))))
         ;; 没有新回合时不再重复回滚。
         (check "第二次回滚为 0"
                (zerop (getf (eikonal.editor.platform:%revert-last-turn) :restored)))
         ;; disarm 后的记录被忽略。
         (eikonal.editor.platform:record-source-checkpoint a)
         (check "未 armed 的记录被忽略"
                (zerop (getf (eikonal.editor.platform:%revert-last-turn) :restored))))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

(format t "~&@@@ B6-SOURCE-CHECKPOINT checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
