;;; 审计：typeset 内核的冻结几何 fixture。
;;;
;;; T5b 后不再以旧 LAYOUT-DOCUMENT 作参照（旧实现要删）；这里用固定度量 + 已知
;;; 文本，把行数、每行 y、每个 text-box 的 (text x width) 冻结成 fixture。
;;; 改引擎若改变断行/几何，这里会直接报出来，而不是跟着旧实现一起漂。
;;;
;;;   sbcl --non-interactive --load check-typesetting-parity.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun text-boxes (line)
  (remove-if-not #'eikonal.typesetting:text-box-p
                 (eikonal.typesetting:line-box-boxes line)))

(defun text-fixture (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout)
        collect (list (eikonal.typesetting:line-box-y line)
                      (loop for box in (text-boxes line)
                            collect (list (eikonal.typesetting:text-box-string box)
                                          (eikonal.typesetting:box-x box)
                                          (eikonal.typesetting:box-width box))))))

(let* ((document (eikonal.document:make-text-document
                  (format nil "alpha beta gamma delta")))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 70))
       (expected '((0.0 (("alpha" 0.0 40.0)))
                   (14.0 (("beta" 0.0 32.0)))
                   (28.0 (("gamma" 0.0 40.0)))
                   (42.0 (("delta" 0.0 40.0))))))
  (check "窄宽度 4 行且几何与 fixture 一致"
         (equal expected (text-fixture layout))
         (format nil "~s" (text-fixture layout)))
  (check "总高度 = 4 行 × 14"
         (= 56.0 (eikonal.typesetting:layout-height layout))
         (format nil "~a" (eikonal.typesetting:layout-height layout)))
  (check "总宽度 = 最宽行 40"
         (= 40.0 (eikonal.typesetting:layout-width layout))))

(let* ((document (eikonal.document:make-text-document
                  (format nil "alpha~%beta")))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 1000))
       (expected '((0.0 (("alpha" 0.0 40.0)))
                   (14.0 (("beta" 0.0 32.0))))))
  (check "显式换行 2 行且几何与 fixture 一致"
         (equal expected (text-fixture layout))
         (format nil "~s" (text-fixture layout))))

(let* ((document (eikonal.document:make-text-document "中文ab"))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 24)))
  (check "CJK 双宽：24px 宽度折成多行"
         (> (length (eikonal.typesetting:layout-lines layout)) 1))
  (check "CJK 每行不超过 24px"
         (every (lambda (line)
                  (<= (eikonal.typesetting:box-width line) 24.0))
                (eikonal.typesetting:layout-lines layout))))

;;; ---------------------------------------------------------------------------
;;; K1c-2b：扩展能拿到的「打包成盒」原语（hbox / vbox）
;;; ---------------------------------------------------------------------------

(let* ((a (eikonal.typesetting:make-text-box
           :width 10 :height 6 :depth 2 :string "a"))
       (b (eikonal.typesetting:make-text-box
           :width 20 :height 8 :depth 1 :string "bb"))
       (row (eikonal.typesetting:hbox-from-boxes (list a b))))
  (check "hbox 宽 = 子盒宽之和" (= 30 (eikonal.typesetting:box-width row)))
  (check "hbox 子盒 x 依次累加"
         (equal (mapcar #'eikonal.typesetting:box-x
                        (eikonal.typesetting:hbox-children row))
                '(0 10)))
  (check "hbox 高/深取子盒最大"
         (and (= 8 (eikonal.typesetting:box-height row))
              (= 2 (eikonal.typesetting:box-depth row))))
  (let ((column (eikonal.typesetting:vbox-from-boxes (list a b))))
    (check "vbox 高 = 子盒高之和、宽取最大"
           (and (= 14 (eikonal.typesetting:box-height column))
                (= 20 (eikonal.typesetting:box-width column))))
    (check "vbox 子盒 x 归零"
           (equal (mapcar #'eikonal.typesetting:box-x
                          (eikonal.typesetting:vbox-children column))
                  '(0 0)))))

;;; ---------------------------------------------------------------------------
;;; Q1-A1 升级候选第 10 条（2026-11-05）：行内对象 / CJK 混排 / 宽度边界
;;;
;;; 原来的 fixture 只有纯拉丁文本，覆盖不到三类最容易被改坏的几何：
;;;   * 行内对象盒的位置与 `box-node-index`（对象在行里占多宽、后面文字从哪开始）；
;;;   * CJK 混排时的双宽与 CJK↔拉丁间距盒；
;;;   * 断行宽度的**边界值**（刚好放得下 / 差 1px）。
;;; ---------------------------------------------------------------------------

(defclass audit-inline-object (eikonal.document:inline-object) ()
  (:documentation "审计专用的行内对象：固定 8×8 的规则盒。"))

(defmethod eikonal.typesetting:typeset-node ((node audit-inline-object) context)
  (declare (ignore context))
  (eikonal.typesetting:make-rule :width 8.0 :height 8.0 :depth 2.0))

(let* ((object (make-instance 'audit-inline-object))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "ab")
                               object
                               (eikonal.document:make-text-run "cd"))))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 400))
       (boxes (eikonal.typesetting:line-box-boxes
               (aref (eikonal.typesetting:layout-lines layout) 0))))
  (check "行内对象在行里占 8px，后面的文字从 x=24 继续"
         (and (= 3 (length boxes))
              (= 16.0 (eikonal.typesetting:box-x (second boxes)))
              (= 8.0 (eikonal.typesetting:box-width (second boxes)))
              (= 24.0 (eikonal.typesetting:box-x (third boxes))))
         (format nil "~s" (mapcar (lambda (box) (list (eikonal.typesetting:box-x box)
                                                     (eikonal.typesetting:box-width box)))
                                  boxes)))
  (check "行内对象盒的节点下标是 1（不是 -1、也不是文字节点）"
         (and (eql 1 (eikonal.typesetting:box-node-index (second boxes)))
              (eql 0 (eikonal.typesetting:text-box-node-index (first boxes)))
              (eql 2 (eikonal.typesetting:text-box-node-index (third boxes))))
         (format nil "~s" (mapcar (lambda (box)
                                    (if (eikonal.typesetting:text-box-p box)
                                        (eikonal.typesetting:text-box-node-index box)
                                        (eikonal.typesetting:box-node-index box)))
                                  boxes)))
  (check "行高取文字与对象的最大值（对象更矮，仍是 11/3）"
         (let ((line (aref (eikonal.typesetting:layout-lines layout) 0)))
           (and (= 11.0 (eikonal.typesetting:line-box-ascent line))
                (= 3.0 (eikonal.typesetting:line-box-descent line))))))

;; CJK↔拉丁之间插 4px 间距盒（:cjk-spacing t）。
(let* ((document (eikonal.document:make-text-document "中a"))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 1000 :cjk-spacing t))
       (boxes (eikonal.typesetting:line-box-boxes
               (aref (eikonal.typesetting:layout-lines layout) 0))))
  (check "CJK 与拉丁之间插一个 4px 的间距盒"
         (and (= 3 (length boxes))
              (= 16.0 (eikonal.typesetting:box-x (second boxes)))
              (= 4.0 (eikonal.typesetting:box-width (second boxes)))
              (= 20.0 (eikonal.typesetting:box-x (third boxes))))
         (format nil "~s" (mapcar (lambda (box) (list (eikonal.typesetting:box-x box)
                                                     (eikonal.typesetting:box-width box)))
                                  boxes))))

;; 断行宽度边界：alpha(40) + 空格(8) + beta(32) = 80。
(dolist (case '((79 . 2) (80 . 1) (81 . 1)))
  (destructuring-bind (width . lines) case
    (let* ((document (eikonal.document:make-text-document "alpha beta"))
           (layout (eikonal.typesetting:typeset-document
                    document (eikonal.typesetting:make-fixed-metrics) :width width)))
      (check (format nil "宽度 ~d 时排 ~d 行（边界不会多断/少断）" width lines)
             (= lines (length (eikonal.typesetting:layout-lines layout)))
             (format nil "~d" (length (eikonal.typesetting:layout-lines layout)))))))

(unless (report-audit :label "typeset 冻结 fixture") (uiop:quit 1))
(format t "@@@ TYPESETTING-PARITY-OK~%")
(finish-output)
