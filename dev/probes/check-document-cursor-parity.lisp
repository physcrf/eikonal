;;; check-document-cursor-parity.lisp --- DC1 D5：edit cursor 与 focus navigable 同一运动语义。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-cursor-parity.lisp
;;;
;;; 在同一个 document 的每个 caret 缝隙上，逐项比较：
;;;
;;;   edit:move document-cursor UNIT DIRECTION
;;;   eikonal.focus:navigable-next/prev document POSITION UNIT
;;;
;;; UC1 D7 起**没有允许的差异**：focus 与 edit 都委托 document-motion，:line 在
;;; 两边都是「下一行同列（列夹到行宽）」；行首语义是 focus 派生的 :line-start，
;;; 不计入 edit parity。覆盖 edit 的 10 个可用单位：
;;;   character( item ) word sentence paragraph line semi-line line-boundary
;;;   buffer semi-buffer buffer-boundary
;;; PAGE 显式不支持（navigable-capabilities 不含，document-position-move 报错）。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defpackage #:document-cursor-parity-probe
  (:use #:common-lisp)
  (:local-nicknames (#:doc #:eikonal.document)
                    (#:edit #:eikonal.text.editing)
                    (#:buf #:eikonal.buffer)))

(in-package #:document-cursor-parity-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

;;; ---------------------------------------------------------------------------
;;; Fixtures：扁平 text-document + 结构 block document + CJK + 空
;;; ---------------------------------------------------------------------------

(defun make-flat-document ()
  (buf:make-text-document-from-string
   "alpha beta gamma
second line here

third paragraph"))

(defun make-tree-document ()
  (doc:make-simple-document
   :nodes (list (doc:make-block
                 :paragraph
                 (list (doc:make-text-run "one two")
                       (doc:make-line-break)
                       (doc:make-text-run "three four")))
                (doc:make-block
                 :paragraph
                 (list (doc:make-text-run "gamma delta")))
                (doc:make-block
                 :paragraph
                 (list (doc:make-text-run "last one"))))))

(defun make-cjk-document ()
  (buf:make-text-document-from-string "你好 世界。再见"))

(defun fixtures ()
  (list (cons "flat" (make-flat-document))
        (cons "tree" (make-tree-document))
        (cons "cjk" (make-cjk-document))
        (cons "empty" (buf:make-text-document-from-string ""))))

;;; ---------------------------------------------------------------------------
;;; 遍历 caret 缝隙
;;; ---------------------------------------------------------------------------

(defun caret-gaps (document)
  (let ((gaps '()))
    (loop for gap = (or (buf:document-position-caret-start document)
                        (buf:document-position-start document))
          then (doc:document-gap-next document gap)
          while gap
          do (push gap gaps))
    (nreverse gaps)))

(defun line-column (document position)
  (if (typep document 'buf:text-document)
      (buf:text-document-line-column document position)
      (buf:document-position-line-column document position)))

(defun edit-move-target (document position unit direction)
  "返回 (values kind target)；kind = :moved/:boundary/:other。"
  (let ((cursor (buf:make-document-cursor document position)))
    (handler-case
        (progn (edit:move cursor unit direction)
               (values :moved (buf:document-cursor-position cursor)))
      (buf:document-cursor-boundary-error ()
        (values :boundary nil))
      (condition (condition) (values :other condition)))))

;;; ---------------------------------------------------------------------------
;;; 1. character / word / paragraph：逐缝隙完全一致
;;; ---------------------------------------------------------------------------

(defun check-parity-unit (fixture-name document unit unit-name
                          focus-next focus-prev)
  (let ((failures '()))
    (dolist (gap (caret-gaps document))
      (dolist (spec (list (cons :forward focus-next)
                          (cons :backward focus-prev)))
        (let* ((direction (car spec))
               (focus-target (funcall (cdr spec) document gap)))
          (multiple-value-bind (kind edit-target)
              (edit-move-target document gap unit direction)
            (cond
              ((and (null focus-target) (eq kind :boundary))
               ;; 一致：focus 的「没有下一步」= edit 的 boundary error。
               nil)
              ((null focus-target)
               (push (list gap direction :focus-nil kind edit-target) failures))
              ((not (eq kind :moved))
               (push (list gap direction focus-target kind) failures))
              ((not (doc:position-same-gap-p document focus-target edit-target))
               (push (list gap direction focus-target edit-target) failures))))))
    (check (format nil "~a / ~a：focus 与 edit 逐步一致" fixture-name unit-name)
           (null failures)
           (format nil "~d 个反例：~s" (length failures)
                   (subseq failures 0 (min 3 (length failures))))))))

(defun focus-next (unit)
  (lambda (document gap)
    (eikonal.focus:navigable-next document gap unit)))

(defun focus-prev (unit)
  (lambda (document gap)
    (eikonal.focus:navigable-prev document gap unit)))

(dolist (fixture (fixtures))
  (destructuring-bind (fixture-name . document) fixture
    (check-parity-unit fixture-name document edit:item "character"
                       (focus-next :character) (focus-prev :character))
    (check-parity-unit fixture-name document edit:word "word"
                       (focus-next :word) (focus-prev :word))
    (check-parity-unit fixture-name document edit:sentence "sentence"
                       (focus-next :sentence) (focus-prev :sentence))
    (check-parity-unit fixture-name document edit:paragraph "paragraph"
                       (focus-next :paragraph) (focus-prev :paragraph))
    (check-parity-unit fixture-name document edit:line "line"
                       (focus-next :line) (focus-prev :line))
    (check-parity-unit fixture-name document edit:semi-line "semi-line"
                       (focus-next :semi-line) (focus-prev :semi-line))
    (check-parity-unit fixture-name document edit:line-boundary "line-boundary"
                       (focus-next :line-boundary) (focus-prev :line-boundary))
    (check-parity-unit fixture-name document edit:buffer "buffer"
                       (focus-next :buffer) (focus-prev :buffer))
    (check-parity-unit fixture-name document edit:semi-buffer "semi-buffer"
                       (focus-next :semi-buffer) (focus-prev :semi-buffer))
    (check-parity-unit fixture-name document edit:buffer-boundary
                       "buffer-boundary"
                       (focus-next :buffer-boundary)
                       (focus-prev :buffer-boundary))))

;;; ---------------------------------------------------------------------------
;;; 2. 派生的 :line-start（不计入 edit parity）
;;; ---------------------------------------------------------------------------

(let ((failures '())
      (cases 0))
  (dolist (fixture (fixtures))
    (destructuring-bind (fixture-name . document) fixture
      (declare (ignore fixture-name))
      (dolist (gap (caret-gaps document))
        (incf cases)
        (let ((next (eikonal.focus:navigable-next document gap :line-start))
              (prev (eikonal.focus:navigable-prev document gap :line-start)))
          ;; forward 必须真的是下一行行首（或 nil）。
          (when next
            (unless (and (buf:document-position-line-start-p document next)
                         (not (doc:position-same-gap-p document gap next)))
              (push (list document gap :forward next) failures)))
          ;; backward 回本行行首，已在行首才退上一行。
          (unless (or (null prev)
                      (buf:document-position-line-start-p document prev))
            (push (list document gap :backward prev) failures))
          ;; :line 与 :line-start 不再是同一个语义：列 >0 时 line 保留列。
          (when (plusp (nth-value 1 (line-column document gap)))
            (let ((line-next (eikonal.focus:navigable-next document gap :line)))
              (when (and line-next
                         (buf:document-position-line-start-p document line-next)
                         (not (doc:position-same-gap-p document line-next next)))
                (push (list document gap :line-line-start-collapsed line-next next)
                      failures))))))))
  (check (format nil "派生 :line-start 与 :line 分离（~d 个缝隙）" cases)
         (null failures)
         (format nil "~d 个反例：~s" (length failures)
                 (subseq failures 0 (min 3 (length failures))))))

;;; ---------------------------------------------------------------------------
;;; 3. capabilities / unsupported page
;;; ---------------------------------------------------------------------------

(dolist (fixture (fixtures))
  (destructuring-bind (fixture-name . document) fixture
    (let ((caps (eikonal.focus:navigable-capabilities document)))
      (check (format nil "~a：capabilities 含 10 个 edit 单位 + :line-start"
                     fixture-name)
             (and (subsetp '(:character :word :sentence :paragraph :line
                             :semi-line :line-boundary
                             :buffer :semi-buffer :buffer-boundary
                             :line-start)
                           caps)
                  (not (member :page caps)))))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ document cursor parity 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-CURSOR-PARITY-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-CURSOR-PARITY-FAILED~%")
           (uiop:quit 1)))
