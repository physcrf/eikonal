;;; 常驻 REPL 探针：打印 frame 里各窗格的绝对区域，用来确认标签栏接进布局后
;;; 的位置关系（标签栏在 rack 上方、rack 不被压住、info/minibuffer 在下面）。
;;;   ./repl-eval.sh probe-tab-layout.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun probe-abs-region (sheet)
  "SHEET 在**窗口坐标**里的区域（走 sheet-native-transformation，嵌套窗格也对）。"
  (multiple-value-bind (x y) (eikonal.clim:transform-position
                              (eikonal.clim:sheet-native-transformation sheet) 0 0)
    (let ((w (eikonal.clim:bounding-rectangle-width sheet))
          (h (eikonal.clim:bounding-rectangle-height sheet)))
      (list (round x) (round y) (round w) (round h)))))

(defun probe-class-name (sheet)
  "窗格的类名（不碰包导出与否的问题）。"
  (let ((name (class-name (class-of sheet))))
    (if name (symbol-name name) "ANONYMOUS")))

(on-frame-result
 (lambda ()
   (let* ((frame *frame*)
          (top (eikonal.clim:frame-top-level-sheet frame))
          (rows '()))
     (eikonal.clim:map-over-sheets
      (lambda (sheet)
        (push (list (probe-class-name sheet) (probe-abs-region sheet)) rows))
      top)
     (list :tab-bar-height eikonal.clim.base::*tab-bar-height*
           :scroll-height eikonal.clim.base::*window-scroll-height*
           :sheets (nreverse rows)))))
