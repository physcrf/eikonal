;;; 审计：DS1 P2 的 document cursor 与 cluffer cursor 对拍。
;;;
;;;   sbcl --non-interactive --load check-document-cursor.lisp
;;;
;;; 同一个 text.editing SITE（`(make-instance 'edit:site :buffer …)`），一个建在
;;; cluffer buffer 上、一个建在 text-document 上；对同一个 point 施加同一组
;;; text.editing 操作，比较：
;;;
;;;   * 纯文本（DOCUMENT-PLAIN-TEXT）；
;;;   * 光标 (行, 列)；
;;;   * 文档末尾判断、cursor 顺序判断；
;;;   * 边界上的操作「两边都报错」，不是一边悄悄 clamp；
;;;   * 1000 次确定性随机编辑后文本仍逐字节一致。
;;;
;;; 不比较 undo 深度：cluffer 的 INSERT-ITEMS 直接走 C: 原语，事务由命令循环开；
;;; document cursor 的插入自己开 document 事务。两者在「命令外层有事务」时一致，
;;; 审计里不 fake 命令循环。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

;;; ---------------------------------------------------------------------------
;;; 两个 site
;;; ---------------------------------------------------------------------------

(defun make-buffer (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun make-sites (text)
  (let* ((buffer (make-buffer text))
         (document (eikonal.base:make-text-document-from-string text)))
    (list (make-instance 'eikonal.text.editing:site :buffer buffer)
          (make-instance 'eikonal.text.editing:site :buffer document))))

(defun site-plain (site)
  (eikonal.document:document-plain-text
   (eikonal.text.editing:cursor-buffer (eikonal.text.editing:point site))))

(defun site-line (site)
  (eikonal.text.editing:cursor-line-number (eikonal.text.editing:point site)))

(defun site-column (site)
  (eikonal.text.editing:cursor-column (eikonal.text.editing:point site)))

(defun compare-sites (label cluffer document &optional expected-plain)
  (check (format nil "~a：纯文本一致" label)
         (string= (site-plain cluffer) (site-plain document))
         (format nil "cluffer=~s document=~s"
                 (site-plain cluffer) (site-plain document)))
  (when expected-plain
    (check (format nil "~a：纯文本等于预期" label)
           (string= (site-plain document) expected-plain)
           (format nil "got=~s want=~s" (site-plain document) expected-plain)))
  (check (format nil "~a：光标 (行,列) 一致" label)
         (and (= (site-line cluffer) (site-line document))
              (= (site-column cluffer) (site-column document)))
         (format nil "cluffer=~d:~d document=~d:~d"
                 (site-line cluffer) (site-column cluffer)
                 (site-line document) (site-column document)))
  (check (format nil "~a：文末判断一致" label)
         (eq (eikonal.text.editing:cursor-at-end-of-buffer-p
              (eikonal.text.editing:point cluffer))
             (eikonal.text.editing:cursor-at-end-of-buffer-p
              (eikonal.text.editing:point document)))
         ""))

(defmacro with-sites ((cluffer document text) &body body)
  `(let* ((site-pair (make-sites ,text))
          (,cluffer (first site-pair))
          (,document (second site-pair)))
     ,@body))

(defun operation-error (thunk)
  "跑 THUNK；返回 T 表示报了「预期的边界错误」，其余错误原样抛。"
  (handler-case
      (progn (funcall thunk) nil)
    (error (condition)
      (if (or (eikonal.text.editing:buffer-boundary-error-p condition)
              (eikonal.text.editing:buffer-error-p condition)
              (typep condition 'eikonal.text.editing:editing-condition))
          t
          (error condition)))))

(defun do-both (cluffer document thunk-maker)
  "两个 site 跑同一个操作，断言错误与否一致。"
  (let ((left (operation-error (lambda () (funcall thunk-maker cluffer))))
        (right (operation-error (lambda () (funcall thunk-maker document)))))
    (check "两边对同一操作给同样的成功/失败"
           (eq left right)
           (format nil "cluffer=~s document=~s" left right))))

(defun point (site)
  (eikonal.text.editing:point site))

;;; ---------------------------------------------------------------------------
;;; 1. 逐步操作
;;; ---------------------------------------------------------------------------

(defun check-sequence (label text operations)
  (with-sites (cluffer document text)
    (compare-sites (format nil "~a（初始）" label) cluffer document text)
    (loop for (op . args) in operations
          for index from 1
          do (flet ((run (site)
                      (ecase op
                        (:insert-items
                         (eikonal.text.editing:insert-items (point site)
                                                            (first args)))
                        (:insert-item
                         (eikonal.text.editing:insert-item (point site)
                                                           (first args)))
                        (:insert-newline
                         (eikonal.text.editing:insert-newline (point site)))
                        (:move
                         (eikonal.text.editing:move-cursor-to-line
                          (point site) (first args) (second args)))
                        (:delete-forward
                         (eikonal.text.editing:delete-item-forward (point site)))
                        (:delete-backward
                         (eikonal.text.editing:delete-item-backward (point site))))))
               (do-both cluffer document #'run))
             (compare-sites (format nil "~a（第 ~d 步 ~a）" label index op)
                            cluffer document))))

(check-sequence "插入/移动/删除" (format nil "abc~%def~%")
                '((:insert-items "XY")
                  (:move 0 :end)
                  (:insert-newline)
                  (:insert-items "Q")
                  (:move 2 1)
                  (:delete-backward)
                  (:delete-forward)
                  (:move 0 1)
                  (:insert-item #\Z)
                  (:move 1 0)
                  (:delete-forward)))

(check-sequence "空文档/单行/边界" ""
                '((:insert-items "hello")
                  (:move 0 :end)
                  (:delete-forward)
                  (:move 0 0)
                  (:delete-backward)
                  (:insert-newline)
                  (:insert-items "world")))

(check-sequence "多行拆合" (format nil "aaa~%bbb~%ccc~%")
                '((:move 1 0)
                  (:delete-backward)
                  (:move 0 :end)
                  (:delete-forward)
                  (:move 1 :end)
                  (:delete-forward)
                  (:move 0 0)
                  (:insert-items "X")))

;;; ---------------------------------------------------------------------------
;;; 2. clone / mark / 顺序
;;; ---------------------------------------------------------------------------

(with-sites (cluffer document (format nil "alpha~%beta~%"))
  (dolist (site (list cluffer document))
    (eikonal.text.editing:move-cursor-to-line (point site) 1 2))
  (let ((cluffer-clone (eikonal.text.editing:clone-cursor (point cluffer)))
        (document-clone (eikonal.text.editing:clone-cursor (point document))))
    (eikonal.text.editing:move-cursor-to-line cluffer-clone 0 1)
    (eikonal.text.editing:move-cursor-to-line document-clone 0 1)
    (check "clone 独立移动后行号一致"
           (= (eikonal.text.editing:cursor-line-number cluffer-clone)
              (eikonal.text.editing:cursor-line-number document-clone))
           "")
    (check "clone 独立移动后列号一致"
           (= (eikonal.text.editing:cursor-column cluffer-clone)
              (eikonal.text.editing:cursor-column document-clone))
           "")
    (check "原 point 没被 clone 移动"
           (and (= 1 (site-line cluffer)) (= 1 (site-line document)))
           ""))
  (dolist (site (list cluffer document))
    (setf (eikonal.text.editing:mark site)
          (eikonal.text.editing:clone-cursor (point site))
          (eikonal.text.editing:mark-active-p site) t))
  (check "mark 行号一致"
         (= (eikonal.text.editing:cursor-line-number
             (eikonal.text.editing:mark cluffer))
            (eikonal.text.editing:cursor-line-number
             (eikonal.text.editing:mark document)))
         "")
  (check "mark 列号一致"
         (= (eikonal.text.editing:cursor-column
             (eikonal.text.editing:mark cluffer))
            (eikonal.text.editing:cursor-column
             (eikonal.text.editing:mark document)))
         "")
  (check "mark 激活状态一致"
         (eq (eikonal.text.editing:mark-active-p cluffer)
             (eikonal.text.editing:mark-active-p document))
         "")
  (eikonal.text.editing:move-cursor-to-line (point cluffer) 0 0)
  (eikonal.text.editing:move-cursor-to-line (point document) 0 0)
  (check "point 在 mark 之前时 cursor-before-p 一致"
         (eq (eikonal.text.editing:cursor-before-p
              (point cluffer) (eikonal.text.editing:mark cluffer))
             (eikonal.text.editing:cursor-before-p
              (point document) (eikonal.text.editing:mark document)))
         ""))

;;; ---------------------------------------------------------------------------
;;; 3. 1000 次确定性随机编辑
;;; ---------------------------------------------------------------------------

(defparameter *seed* 20261109)

(defun next-random (limit)
  (setf *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648))
  (mod (ash *seed* -8) limit))

(defun random-character ()
  (code-char (+ 97 (next-random 26))))

(defun random-text ()
  (if (zerop (next-random 6))
      (format nil "~c~%" (random-character))
      (with-output-to-string (out)
        (dotimes (i (1+ (next-random 3)))
          (write-char (random-character) out)))))

(defun random-position (site)
  "在当前文档的合法范围内取一个 (行, 列)。"
  (let* ((buffer (eikonal.text.editing:cursor-buffer (point site)))
         (count (eikonal.text.editing:buffer-line-count buffer))
         (line (next-random count))
         (width (eikonal.text.editing:buffer-line-width buffer line)))
    (values line (next-random (1+ width)))))

(with-sites (cluffer document (format nil "one~%two words~%three~%"))
  (let ((failures 0))
    (dotimes (iteration 1000)
      (declare (ignore iteration))
      ;; 操作参数只生成一次：两个 site 必须收到同一个字符串/同一个目标位置，
      ;; 否则对拍的是两次不同的随机编辑。
      (let* ((op (next-random 10))
             (text (when (<= op 3) (random-text))))
        (multiple-value-bind (line column)
            (if (>= op 8) (random-position cluffer) (values nil nil))
          (flet ((run (site)
                   (case op
                     ((0 1 2 3)
                      (eikonal.text.editing:insert-items (point site) text))
                     ((4 5)
                      (eikonal.text.editing:delete-item-forward (point site)))
                     ((6 7)
                      (eikonal.text.editing:delete-item-backward (point site)))
                     (t
                      (eikonal.text.editing:move-cursor-to-line
                       (point site) line column)))))
            (let ((left (operation-error (lambda () (run cluffer))))
                  (right (operation-error (lambda () (run document)))))
              (unless (eq left right)
                (incf failures))))))
      (unless (string= (site-plain cluffer) (site-plain document))
        (incf failures)))
    (check "1000 次随机编辑：文本逐字节一致" (zerop failures)
           (format nil "失败 ~d 次" failures))
    (check "1000 次随机编辑：光标位置一致"
           (and (= (site-line cluffer) (site-line document))
                (= (site-column cluffer) (site-column document)))
           (format nil "cluffer=~d:~d document=~d:~d"
                   (site-line cluffer) (site-column cluffer)
                   (site-line document) (site-column document)))
    (check "1000 次随机编辑后文档非空"
           (plusp (length (site-plain document)))
           "")))

;;; ---------------------------------------------------------------------------
;;; 4. text-document 也实现应用层访问器
;;; ---------------------------------------------------------------------------

(let ((document (eikonal.base:make-text-document-from-string
                 (format nil "aa~%bbbb~%"))))
  (check "buffer-line-count"
         (= 3 (eikonal.text.editing:buffer-line-count document)) "")
  (check "buffer-line-width"
         (and (= 2 (eikonal.text.editing:buffer-line-width document 0))
              (= 4 (eikonal.text.editing:buffer-line-width document 1)))
         "")
  (check "buffer-line-string"
         (string= "bbbb" (eikonal.text.editing:buffer-line-string document 1)) "")
  (check "buffer-line-items"
         (equalp #(#\a #\a) (eikonal.text.editing:buffer-line-items document 0)) "")
  (check "buffer-line-item-at"
         (eql #\b (eikonal.text.editing:buffer-line-item-at document 1 2)) ""))

(unless (report-audit :label "document cursor（cluffer ↔ text-document）")
  (sb-ext:exit :code 1))
(format t "~&@@@ DOCUMENT-CURSOR-OK~%")
(finish-output)
