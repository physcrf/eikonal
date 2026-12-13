;;; check-buffer-modified.lisp --- buffer 改动标记的语义与 O(1) 成本。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-buffer-modified.lisp
;;;
;;; 2026-12-13 光标快速移动卡顿：状态条每次光标移动都问 BUFFER-MODIFIED-P，
;;; 旧实现每次都构造整份 document-form 再深比较（4000 行 ~20ms/次，随文档线性
;;; 增长）。这里钉住两件事：
;;;   1. 语义不变：保存点、编辑、撤销回保存点、重做、整块替换；
;;;   2. 成本 O(1)：200 次询问在 100ms 内（旧实现 ~4s）。
;;;
;;; 手动探针，不进 make test。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.buffer-storage" :silent t)
  (ql:quickload "eikonal.file-io" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun ms (start)
  (* 1000.0 (/ (- (get-internal-real-time) start)
               internal-time-units-per-second)))

(defun make-buffer ()
  (eikonal.buffer::make-text-buffer-from-string
   (with-output-to-string (out)
     (dotimes (i 4000)
       (format out "line ~d: ~a~%" i
               (with-output-to-string (s)
                 (dotimes (j 70)
                   (write-char (code-char (+ 97 (mod (+ i j) 26))) s))))))))

(defun modified-p (buffer)
  (eikonal.file-io:buffer-modified-p buffer))

(let* ((buffer (make-buffer))
       (document buffer))
  (eikonal.file-io:note-buffer-saved buffer)
  (check "刚保存：没改" (not (modified-p buffer)))

  (eikonal.document:document-insert
   document (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "X")))
  (check "插入后：改过" (modified-p buffer))

  (check "撤销成功" (eikonal.document:document-undo document))
  (check "撤销回保存点：没改" (not (modified-p buffer)))

  (check "重做成功" (eikonal.document:document-redo document))
  (check "重做后：改过" (modified-p buffer))

  (eikonal.document:document-undo document)
  (eikonal.file-io:note-buffer-saved buffer)
  (check "重新保存：没改" (not (modified-p buffer)))

  (eikonal.buffer:note-whole-buffer-change buffer)
  (check "整块替换（change-generation）后：改过" (modified-p buffer))

  ;; 旧对象/旧热装载：没有 O(1) 指纹时退回深比较，语义仍然对。
  (setf (eikonal.buffer:buffer-properties buffer) nil)
  (check "无指纹回退：重新保存后没改"
         (progn (eikonal.file-io:note-buffer-saved buffer)
                (setf (eikonal.buffer:buffer-properties buffer) nil)
                (not (modified-p buffer))))
  (eikonal.document:document-insert
   document (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "Y")))
  (check "无指纹回退：插入后改过" (modified-p buffer)))

;; 成本：保存点的 200 次询问。旧实现每次深比较，4000 行实测 ~20ms/次。
(let ((buffer (make-buffer)))
  (eikonal.file-io:note-buffer-saved buffer)
  (let* ((start (get-internal-real-time)))
    (dotimes (i 200) (modified-p buffer))
    (let ((elapsed (ms start)))
      (format t "~&@@@ 200 次 modified-p：~,3fms（旧实现约 4000ms）~%" elapsed)
      (check "O(1) 成本（200 次 < 100ms）" (< elapsed 100) elapsed))))

(format t "~&@@@ BUFFER-MODIFIED：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BUFFER-MODIFIED-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BUFFER-MODIFIED-FAILED~%") (uiop:quit 1)))
