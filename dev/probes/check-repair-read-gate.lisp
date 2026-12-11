;;; check-repair-read-gate.lisp --- EM3 S8: bounded source reads in :repair.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-repair-read-gate.lisp
;;;
;;; 最终 EM3 对照里 eikonal 的 read 结果总计 ~143k 字符（有 400 行和整文件），
;;; 是 token 差的主要来源。S8 只限制 :repair 下 .lisp/.asd/.lsp 的 read：
;;; 必须 offset+limit，且 limit ≤ 200；日志/页面/图片不受影响。
;;; 这个探针测纯判定，不建窗口、不连模型。
(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun allowed (path offset-p offset limit-p limit)
  (eikonal.chat.harness::%repair-read-request-allowed-p
   path offset-p offset limit-p limit))

(dolist (case `(("dev/probes/check-util.lisp" t 1 t 200)
                ("code/foo.lisp" t 520 t 200)
                ("eikonal.chat.harness.asd" t 1 t 120)
                ("notes.md" nil nil nil nil)
                ("/tmp/log.txt" nil nil nil nil)))
  (destructuring-bind (path op o lp l) case
    (multiple-value-bind (ok reason) (allowed path op o lp l)
      (check (format nil "放行：~a offset=~s limit=~s" path op l)
             (and ok (null reason)) reason))))

(dolist (case `(("code/foo.lisp" nil nil nil nil)
                ("code/foo.lisp" t 520 nil nil)
                ("code/foo.lisp" t 1 t 400)
                ("code/foo.asd" nil nil t 50)))
  (destructuring-bind (path op o lp l) case
    (multiple-value-bind (ok reason) (allowed path op o lp l)
      (check (format nil "拒绝：~a offset=~s limit=~s" path op l)
             (and (not ok) (search "REPAIR_READ_WINDOW" reason) t)
             reason))))

(check "门默认关（EIKONAL_REPAIR_READ_GATE 未设）"
       (not (eikonal.chat.harness::repair-read-gate-enabled-p)))
(setf (uiop:getenv "EIKONAL_REPAIR_READ_GATE") "1")
(check "门可显式打开"
       (eikonal.chat.harness::repair-read-gate-enabled-p))

(format t "~&@@@ REPAIR-READ-GATE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
