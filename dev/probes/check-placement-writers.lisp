;;; check-placement-writers.lisp --- 手摆窗格只允许一个写者（2026-12-11）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-placement-writers.lisp
;;;
;;; CG4.4 把 `%PLACE-WINDOWS` 定为 editor split 的唯一 placement adapter
;;; （manual-hrack/vrack + 只有这一处写 `sheet-region`/`sheet-transformation`）。
;;; 2026-12-11 的 rack 分配 bug（卡片被顶出窗口、Y 向上排序）都长在这块手算算术上；
;;; 本次不拆它，但把「只有它能写 `sheet-transformation`」变成可查的事实：
;;; 静态扫 `code/gui/clim-esa`，除 windows-layout.lisp 之外出现
;;; `(setf (eikonal.clim:sheet-transformation ...)` 就报出来。
;;;
;;; 只查 transformation（位置/父坐标），不查 sheet-region（尺寸）：
;;; document-surface / chat-transcript 按自己的可视宽设 region 是正常排版。
;;;
;;; 手动探针，不进 make test。静态事实，不需要窗口栈。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter +root+
  (merge-pathnames "../../code/gui/clim-esa/" *load-truename*))

(defparameter +allowed+
  '("windows-layout.lisp")
  "Only the CG4.4 placement adapter may set a child sheet's transformation.")

(defun lisp-files (dir)
  (let ((out '()))
    (uiop:collect-sub*directories
     dir (constantly t) (constantly t)
     (lambda (subdir)
       (dolist (file (uiop:directory-files subdir "*.lisp"))
         (push file out))))
    (nreverse out)))

(defun count-transformation-writes (file)
  "Lines that contain a (setf (eikonal.clim:sheet-transformation ...) form."
  (let ((count 0))
    (with-open-file (in file :external-format :utf-8)
      (loop for line = (read-line in nil nil)
            while line
            when (search "(setf (eikonal.clim:sheet-transformation" line)
              do (incf count)))
    count))

(let ((violations '())
      (total 0))
  (dolist (file (lisp-files +root+))
    (let* ((name (file-namestring file))
           (written (count-transformation-writes file)))
      (when (plusp written)
        (incf total written)
        (unless (member name +allowed+ :test #'string=)
          (push (list name written) violations)))))
  (check "至少有一处 placement 写者（%PLACE-WINDOWS 还活着）" (plusp total) total)
  (check "除 windows-layout.lisp 外没有手摆 sheet-transformation"
         (null violations) violations))

(format t "~&@@@ 手摆写者探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ PLACEMENT-WRITERS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PLACEMENT-WRITERS-FAILED~%") (uiop:quit 1)))
