;;;; EL1 P1 惰性盒：大文档只留行几何，盒按需恢复并受 LRU 限制。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/lazy :in :typesetting)

(in-suite :typesetting/lazy)

(defun lazy-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "p0")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "p1")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "p2")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "p3"))))

(test lazy-boxes-start-empty-and-ensure-by-query
  (let* ((*lazy-boxes-threshold* 0)
         (*lazy-boxes-cache-capacity* 2)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200))
         (lines (layout-lines layout)))
    (is (= 4 (length lines)))
    (loop for line across lines
          do (is (null (line-box-boxes line))))
    (let ((boxes (layout-boxes-in layout 0 10)))
      (is (plusp (length boxes)))
      (is (not (null (line-box-boxes (aref lines 0))))))
    (is (null (line-box-boxes (aref lines 3))))))

(test lazy-boxes-caret-ensures-its-line
  (let* ((*lazy-boxes-threshold* 0)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200))
         (caret (multiple-value-list
                 (test-caret layout
                               (eikonal.document:make-document-position 2 0)))))
    (is (not (null (first caret))))
    (is (= 2 (line-box-node-first
              (layout-line-at-y layout (second caret)))))))

(test lazy-boxes-lru-evicts-oldest-paragraph
  (let* ((*lazy-boxes-threshold* 0)
         (*lazy-boxes-cache-capacity* 2)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200))
         (lines (layout-lines layout)))
    (ensure-line-boxes layout (aref lines 0))
    (ensure-line-boxes layout (aref lines 1))
    (ensure-line-boxes layout (aref lines 2))
    ;; 容量 2：最早恢复的第 0 行被逐出，第 2 行保留。
    (is (null (line-box-boxes (aref lines 0))))
    (is (not (null (line-box-boxes (aref lines 2)))))))

;;; ---------------------------------------------------------------------------
;;; 2026-12-11：用户气泡「文字跑到最左」的两条根因，各钉一条断言。
;;; ---------------------------------------------------------------------------

(defun right-aligned-style (paragraph width &optional base)
  "每段都右对齐、全部同组：让 FLUSH 真的叠一份 DX 到盒上。"
  (declare (ignore paragraph width base))
  (list :align :right :group :test))

(test clone-line-does-not-rewrite-the-source-line
  "「克隆」一行不能改写原行的盒坐标。

`%CLONE-LINE` 会把盒的 X 重排成从 0 起的累计宽，`%SHIFT-LINE-X` 之后才是组对齐。
盒对象共享时（段落缓存里的行、以及用同一段落缓存排出来的旧版面都指向同一批盒），
这两步就把**别人手上的几何**改写了：帧线程画到一半的那一帧，气泡按新坐标、正文按
旧坐标 —— 屏幕上是「用户的话在最左边、气泡还在右边」（用户 2026-12-11 报）。"
  (let* ((layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200
                                   :paragraph-style #'right-aligned-style))
         (line (aref (layout-lines layout) 0))
         (box (first (line-box-boxes line)))
         (x (box-x box))
         (clone (eikonal.typesetting::%clone-line line 0)))
    (is (plusp x) "前提：这一行被组对齐位移过")
    (is (= x (box-x box)) "原行的盒坐标被克隆改写了")
    (is (= 0.0 (box-x (first (line-box-boxes clone)))) "克隆行从 0 起")
    (is (not (eq box (first (line-box-boxes clone)))) "克隆行不能共享盒对象")))

(test lazy-restore-keeps-group-align-shift
  "惰性恢复出来的盒要落在行自己所在的位置，而不是 x=0。

恢复源（`:BUILD` → `%PARAGRAPH-LINE-CLONES`）只有缩进，没有 FLUSH 叠上去的组对齐
DX。不补这一份位移，右对齐/居中的行一被 LRU 逐出再恢复就会画到左边距上。"
  (let* ((*lazy-boxes-threshold* 0)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200
                                   :paragraph-style #'right-aligned-style))
         (line (aref (layout-lines layout) 0))
         (line-x (box-x line)))
    (is (plusp line-x) "前提：这一行被组对齐位移过")
    (is (null (line-box-boxes line)))
    (ensure-line-boxes layout line)
    (is (not (null (line-box-boxes line))))
    (is (= line-x (box-x (first (line-box-boxes line))))
        "恢复出来的盒没有补上组对齐位移")))
