;;; check-document-cursor-parity.lisp --- DC1 D5：edit cursor 与 focus navigable 同一运动语义。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-cursor-parity.lisp
;;;
;;; 在同一个 document 的每个 caret 缝隙上，逐项比较：
;;;
;;;   edit:move document-cursor UNIT DIRECTION
;;;   eikonal.focus:navigable-next/prev document POSITION UNIT
;;;
;;; 允许的唯一差异是 line 单位：edit:line 是「下一行同列」（列夹到行宽），focus
;;; :line 是「下一行行首」。探针显式检查这个差异（列 0 时两者相同），不把它藏
;;; 成比较失败。
;;;
;;; 红前基线：focus 与 edit 各自扫一遍（两份实现），paragraph 在扁平
;;; text-document 上不动；修后两边都委托 document-motion。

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
    (check-parity-unit fixture-name document edit:paragraph "paragraph"
                       (focus-next :paragraph) (focus-prev :paragraph))))

;;; ---------------------------------------------------------------------------
;;; 2. line：列 0 时完全一致；列 >0 时 edit 保留列、focus 到行首
;;; ---------------------------------------------------------------------------

(defun check-line-start-parity (fixture-name document)
  "行首缝隙上两个适配器完全一致（line 的唯一语义差是 edit 保留列）。"
  (let ((failures '())
        (line-starts 0))
    (dolist (gap (caret-gaps document))
      (when (buf:document-position-line-start-p document gap)
        (incf line-starts)
        (dolist (spec (list (cons :forward #'eikonal.focus:navigable-next)
                            (cons :backward #'eikonal.focus:navigable-prev)))
          (let* ((direction (car spec))
                 (focus-target (funcall (cdr spec) document gap :line)))
            (multiple-value-bind (kind edit-target)
                (edit-move-target document gap edit:line direction)
              (cond
                ((and (null focus-target) (eq kind :boundary)) nil)
                ((null focus-target)
                 (push (list gap direction :focus-nil kind) failures))
                ((not (eq kind :moved))
                 (push (list gap direction focus-target kind) failures))
                ((not (doc:position-same-gap-p document focus-target edit-target))
                 (push (list gap direction focus-target edit-target) failures))))))))
    (check (format nil "~a / line：行首上 focus 与 edit 一致（~d 个行首）"
                   fixture-name line-starts)
           (and (plusp line-starts) (null failures))
           (format nil "~d 个反例：~s" (length failures)
                   (subseq failures 0 (min 3 (length failures)))))))

(defun check-line-column-preservation (fixture-name document)
  "列 >0 时 edit 保留列（夹到目标行宽），focus 到目标行行首；这是显式差异。"
  (let ((failures '())
        (cases 0))
    (dolist (gap (caret-gaps document))
      (multiple-value-bind (line column) (line-column document gap)
        (when (plusp column)
          (dolist (direction '(:forward :backward))
            (multiple-value-bind (kind edit-target)
                (edit-move-target document gap edit:line direction)
              (let ((focus-target
                      (ecase direction
                        (:forward (eikonal.focus:navigable-next document gap :line))
                        (:backward (eikonal.focus:navigable-prev document gap :line)))))
                (cond
                  ((eq kind :moved)
                   (incf cases)
                   (multiple-value-bind (target-line target-column)
                       (line-column document edit-target)
                     (let* ((expected-line (if (eq direction :forward)
                                               (1+ line) (1- line)))
                            (expected-column
                              (min column
                                   (edit:buffer-line-width document expected-line))))
                       (unless (and (= target-line expected-line)
                                    (= target-column expected-column)
                                    focus-target
                                    (buf:document-position-line-start-p
                                     document focus-target))
                         (push (list gap direction target-line target-column
                                     expected-line expected-column focus-target)
                               failures)))))
                  ((eq kind :boundary)
                   ;; backward 到第一行时 focus 仍回本行行首（不是边界）。
                   (unless (eq direction :forward)
                     (unless (and focus-target
                                  (buf:document-position-line-start-p
                                   document focus-target))
                       (push (list gap direction :focus-not-line-start focus-target)
                             failures))))
                  (t
                   (push (list gap direction kind) failures)))))))))
    (check (format nil "~a / line：列 >0 时 edit 保留列、focus 到行首（~d 例）"
                   fixture-name cases)
           (null failures)
           (format nil "~d 例，~d 个反例：~s" cases (length failures)
                   (subseq failures 0 (min 3 (length failures)))))))

(dolist (fixture (fixtures))
  (destructuring-bind (fixture-name . document) fixture
    (check-line-start-parity fixture-name document)
    ;; 列保留只在 text-document 上承诺（tree 的 line 语义另开窗口）。
    (when (typep document 'buf:text-document)
      (check-line-column-preservation fixture-name document))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ document cursor parity 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-CURSOR-PARITY-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-CURSOR-PARITY-FAILED~%")
           (uiop:quit 1)))
