;;; 审计 17：analyzer 的行账——编辑之后 prefix + suffix 必须正好是缓冲区的行数。
;;;
;;; 这条针对一个被审计漏掉的真实 bug：cluffer 的 update 协议不会报告「缓冲区末尾的行
;;; 被合并掉」这件事（遍历停在 :MODIFY，CREATE 也不清理），于是被删行的 entry 一直留在
;;; suffix 里，analyzer 比缓冲区多算一行，视图把那行陈旧内容又画出来（实测：3 行合并
;;; 最后一行后 buffer=2 而 analyzer=3）。SCAVENGE 现在在 update 之后调
;;; TRIM-ANALYZER-TO-BUFFER 把账收平。
;;;
;;;   sbcl --non-interactive --load check-analyzer-lines.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defun make-buffer (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun make-view (buffer)
  (eikonal.editor.base::make-view-for-buffer buffer))

(defun line-list-length (list)
  (if list (eikonal.editor.base:list-size (first list)) 0))

(defun analyzer-line-count (view)
  "PREFIX + SUFFIX 的行数，也就是视图以为缓冲区有几行。"
  (let ((analyzer (eikonal.base:analyzer view)))
    (+ (line-list-length (eikonal.editor.base:line-prefix analyzer))
       (line-list-length (eikonal.editor.base:line-suffix analyzer)))))

(defun sync (view)
  (eikonal.base:update-view-from-analyzer view (eikonal.base:analyzer view)))

(defun analyzer-contents (view line-number)
  "LINE-NUMBER 在 analyzer 里的内容，找不到就 NIL（不碰布局/绘制）。

prefix 的 entry 按 LIST-LENGTH 找（它 = 行号 + 1）；suffix 的 entry 的 LIST-LENGTH
是它入栈时 suffix 的条数，不是行号，所以按**位置**找（front 是 prefix 之后的第一行）。"
  (let* ((analyzer (eikonal.base:analyzer view))
         (prefix (eikonal.editor.base:line-prefix analyzer))
         (suffix (eikonal.editor.base:line-suffix analyzer))
         (prefix-count (line-list-length prefix))
         (entry (if (< line-number prefix-count)
                    (find (1+ line-number) prefix
                          :key #'eikonal.editor.base:list-size)
                    (nth (- line-number prefix-count) suffix))))
    (and entry (coerce (eikonal.editor.base:line-contents entry) 'string))))

;;; 1. 合并掉倒数第二行：末尾那行应当从 analyzer 里消失
(let* ((buffer (make-buffer (format nil "line0~%line1~%line2")))
       (view (make-view buffer)))
  (sync view)
  (check "初始三行 analyzer 与缓冲区一致"
         (= (analyzer-line-count view) 3)
         (format nil "analyzer=~a" (analyzer-line-count view)))
  (eikonal.cluffer:join-line (eikonal.cluffer:find-line buffer 1))
  (sync view)
  (check "合并一行后 analyzer 与缓冲区一致"
         (= (analyzer-line-count view) (eikonal.cluffer:line-count buffer))
         (format nil "buffer=~a analyzer=~a"
                 (eikonal.cluffer:line-count buffer) (analyzer-line-count view)))
  (check "合并后第 1 行是合并后的正文，不是陈旧行"
         (equal (analyzer-contents view 1) "line1line2")
         (format nil "第 1 行 = ~s" (analyzer-contents view 1))))

;;; 2. 合并之后再切一刀：账不能越编辑越涨
(let* ((buffer (make-buffer (format nil "a~%b~%c~%d")))
       (view (make-view buffer)))
  (sync view)
  (eikonal.cluffer:join-line (eikonal.cluffer:find-line buffer 2))
  (sync view)
  (let ((cursor (eikonal.text.editing:point buffer)))
    (eikonal.cluffer:detach-cursor cursor)
    (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer 0))
    (setf (eikonal.cluffer:cursor-position cursor) 1)
    (eikonal.cluffer:split-line cursor))
  (sync view)
  (check "合并再切分后 analyzer 与缓冲区一致"
         (= (analyzer-line-count view) (eikonal.cluffer:line-count buffer))
         (format nil "buffer=~a analyzer=~a"
                 (eikonal.cluffer:line-count buffer) (analyzer-line-count view))))

;;; 3. 在末尾按 C-d 删掉换行（走 delete-item-forward，与编辑器同一条路）
(let* ((buffer (make-buffer (format nil "x~%y~%z")))
       (view (make-view buffer)))
  (sync view)
  (let ((cursor (eikonal.text.editing:point buffer)))
    (eikonal.cluffer:detach-cursor cursor)
    (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer 1))
    (setf (eikonal.cluffer:cursor-position cursor) 1)
    (eikonal.text.editing:delete-item-forward cursor))
  (sync view)
  (check "删掉末尾换行后 analyzer 与缓冲区一致"
         (= (analyzer-line-count view) (eikonal.cluffer:line-count buffer))
         (format nil "buffer=~a analyzer=~a"
                 (eikonal.cluffer:line-count buffer) (analyzer-line-count view))))

;;; 4. 改中间一行：update 会把后面几行留在 suffix 里（SKIP 不搬），所以这一条专门
;;;    钉住 suffix 那一侧的账（front 的 list-length 槽必须仍是 suffix 的总数，
;;;    LINE-COUNT 读的就是它）。
(let* ((buffer (make-buffer (format nil "l0~%l1~%l2~%l3~%l4")))
       (view (make-view buffer)))
  (sync view)
  (let ((cursor (eikonal.text.editing:point buffer)))
    (eikonal.cluffer:detach-cursor cursor)
    (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer 1))
    (setf (eikonal.cluffer:cursor-position cursor) 2)
    (eikonal.cluffer:insert-item cursor #\X))
  (sync view)
  (check "改中间一行后 analyzer 与缓冲区一致（suffix 非空）"
         (= (analyzer-line-count view) (eikonal.cluffer:line-count buffer))
         (format nil "buffer=~a analyzer=~a prefix=~a suffix=~a"
                 (eikonal.cluffer:line-count buffer) (analyzer-line-count view)
                 (line-list-length (eikonal.editor.base:line-prefix
                                    (eikonal.base:analyzer view)))
                 (line-list-length (eikonal.editor.base:line-suffix
                                    (eikonal.base:analyzer view)))))
  (check "改过的行读到新内容，别的行不动"
         (equal (mapcar (lambda (n) (analyzer-contents view n)) '(0 1 2 3 4))
                '("l0" "l1X" "l2" "l3" "l4"))
         (format nil "~s" (mapcar (lambda (n) (analyzer-contents view n))
                                  '(0 1 2 3 4)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
