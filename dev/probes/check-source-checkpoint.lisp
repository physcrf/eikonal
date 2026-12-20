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

(let ((state (uiop:ensure-directory-pathname (uiop:getenv "EIKONAL_STATE_DIR"))))
  (when (uiop:directory-exists-p state)
    (uiop:delete-directory-tree state :validate t)))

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
           (check "回滚报告 :rollback-status"
                  (eq :complete (getf result :rollback-status))
                  (format nil "image=~a status=~a"
                          (getf result :image)
                          (getf result :rollback-status)))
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

;;; Generation directories are named "1", "2", ..., "10"; the newest one must
;;; be chosen numerically, never by namestring order ("9" > "10").
(let* ((dir (merge-pathnames "eikonal-source-checkpoint-order/"
                             (uiop:temporary-directory)))
       (path (merge-pathnames "ordered.lisp" dir)))
  (ensure-directories-exist path)
  (unwind-protect
       (progn
         (loop for i from 1 to 10
               do (write-text path (format nil "(defun a () :turn-~d-before)~%" i))
                  (eikonal.editor.platform:begin-source-checkpoint-turn)
                  (eikonal.editor.platform:record-source-checkpoint path)
                  (write-text path (format nil "(defun a () :turn-~d-after)~%" i))
                  (eikonal.editor.platform:end-source-checkpoint-turn))
         (let ((result (eikonal.editor.platform:%revert-last-turn)))
           (check "10 回合后回滚到第 10 回合"
                  (search ":turn-10-before" (read-text path))
                  (format nil "restored=~a" (getf result :restored)))))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

;;; A new process starts its in-image counter at 0, but the checkpoint root
;;; survives.  A new turn must get a fresh generation, not generation 1 again
;;; (whose snapshot would be stale).
(let* ((old-state (uiop:getenv "EIKONAL_STATE_DIR"))
       (state (merge-pathnames "eikonal-source-checkpoint-restart/"
                               (uiop:temporary-directory)))
       (dir (merge-pathnames "eikonal-source-checkpoint-restart-files/"
                             (uiop:temporary-directory)))
       (path (merge-pathnames "restart.lisp" dir)))
  (ensure-directories-exist path)
  (unwind-protect
       (progn
         (when (uiop:directory-exists-p state)
           (uiop:delete-directory-tree state :validate t))
         (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring state))
         (write-text path (format nil "(defun a () :session1-before)~%"))
         (eikonal.editor.platform:begin-source-checkpoint-turn)
         (eikonal.editor.platform:record-source-checkpoint path)
         (write-text path (format nil "(defun a () :session1-after)~%"))
         (eikonal.editor.platform:end-source-checkpoint-turn)
         ;; Simulate a restart: the image counter is back at 0, state dir stays.
         (setf (symbol-value
                (find-symbol "*SOURCE-CHECKPOINT-GENERATION*"
                             "EIKONAL.EDITOR.PLATFORM"))
               0)
         (write-text path (format nil "(defun a () :session2-before)~%"))
         (eikonal.editor.platform:begin-source-checkpoint-turn)
         (eikonal.editor.platform:record-source-checkpoint path)
         (write-text path (format nil "(defun a () :session2-after)~%"))
         (eikonal.editor.platform:end-source-checkpoint-turn)
         (eikonal.editor.platform:%revert-last-turn)
         (check "重启后的新回合不复用旧 generation 快照"
                (search ":session2-before" (read-text path))
                (read-text path)))
    (setf (uiop:getenv "EIKONAL_STATE_DIR") old-state)
    (ignore-errors (uiop:delete-directory-tree state :validate t))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

;;; The disk snapshot stays the disk content while the optional buffer snapshot
;;; carries unsaved buffer text separately.
(let* ((dir (merge-pathnames "eikonal-source-checkpoint-buffer-snapshot/"
                             (uiop:temporary-directory)))
       (path (merge-pathnames "buffer-text.lisp" dir)))
  (ensure-directories-exist path)
  (unwind-protect
       (progn
         (write-text path (format nil "(defun a () :disk-before)~%"))
         (eikonal.editor.platform:begin-source-checkpoint-turn)
         (eikonal.editor.platform:record-source-checkpoint
          path :snapshot-text (format nil "(defun a () :buffer-before)~%"))
         (write-text path (format nil "(defun a () :disk-after)~%"))
         (eikonal.editor.platform:end-source-checkpoint-turn)
         (eikonal.editor.platform:%revert-last-turn)
         (check "显式 buffer 快照不覆盖磁盘快照"
                (search ":disk-before" (read-text path))
                (read-text path)))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

(format t "~&@@@ B6-SOURCE-CHECKPOINT checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
