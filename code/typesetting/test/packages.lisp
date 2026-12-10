;;; typesetting 测试包与 fiveam suite。
(defpackage #:eikonal.typesetting.tests
  (:use #:common-lisp #:fiveam #:eikonal.typesetting)
  (:export #:run-typesetting-tests))

(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting :description "eikonal.typesetting: text layout kernel")

(defun run-typesetting-tests ()
  (let ((results (5am:run :typesetting)))
    (5am:explain! results)
    (5am:results-status results)))

;;; CM3 T2 尾巴：旧几何名（LAYOUT-CARET/…）在测试里的兼容入口。
;;; 生产路径已经只用 stop 几何；这些帮助函数让仍然有价值的回归断言也跑同一套实现，
;;; 旧函数本身随后删除。语义差异（命中会夹到最近的缝隙/行）按新模型断言。
(defun test-caret (layout position &key prefer-next-line)
  (eikonal.typesetting:layout-stop-geometry
   layout position (and prefer-next-line :next)))

(defun test-path-caret (layout path offset &key prefer-next-line)
  (test-caret layout
              (eikonal.document:make-document-position-path path offset)
              :prefer-next-line prefer-next-line))

(defun test-position-at (layout x y)
  "Old LAYOUT-POSITION-AT shape: (values index offset), now via gap hit."
  (let ((hit (eikonal.typesetting:layout-gap-at-pixel layout x y)))
    (when hit
      (let ((position (if (consp hit) (second hit) hit)))
        (values (eikonal.document:document-position-index position)
                (eikonal.document:document-position-offset position))))))

(defun test-path-at (layout x y)
  "Old LAYOUT-PATH-AT shape: (values path offset), now via gap hit."
  (let ((hit (eikonal.typesetting:layout-gap-at-pixel layout x y)))
    (when hit
      (let ((position (if (consp hit) (second hit) hit)))
        (values (eikonal.document:document-position-path position)
                (eikonal.document:document-position-offset position))))))
