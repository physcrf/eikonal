;;; probe-split-tree.lisp — 分区前后把 sheet 树连同坐标一起打出来
;;;
;;;   ./repl-eval.sh probe-split-tree.lisp
;;;
;;; 会话 9 用：上下分之后各块落点不对（y 多 96、下面那块盖住 info、x 掉到 0），
;;; 而且**收成一块之后也不对**（(0 183 1588 1159)，本该 (12 83 1576 1163)）——
;;; 所以问题不在「分」而在重排。这里逐层打印 REL（相对父的平移）与 NATIVE（窗口坐标），
;;; 看是哪一层开始偏的。
(cl:in-package #:cl-user)

(defun dump-sheet (sheet depth)
  (multiple-value-bind (rx ry)
      (eikonal.clim:transform-position (eikonal.clim:sheet-transformation sheet) 0 0)
    (multiple-value-bind (nx ny)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation sheet) 0 0)
      (format t "~&@@@ ~a~a rel=(~a ~a) native=(~a ~a) size=~ax~a~%"
              (make-string (* 2 depth) :initial-element #\space)
              (symbol-name (class-name (class-of sheet)))
              (round rx) (round ry) (round nx) (round ny)
              (round (eikonal.clim:bounding-rectangle-width sheet))
              (round (eikonal.clim:bounding-rectangle-height sheet))))))

(defun dump-subtree (sheet depth)
  (dump-sheet sheet depth)
  (when (< depth 6)
    (dolist (child (ignore-errors (eikonal.clim:sheet-children sheet)))
      (dump-subtree child (1+ depth)))))

(defun dump-all ()
  (let* ((frame *frame*)
         (top (eikonal.clim:frame-top-level-sheet frame))
         (rack (eikonal.editor.base::frame-split-rack frame))
         (n 0))
    (dump-subtree top 0)
    (format t "~&@@@ split-rack=~a children=~a~%"
            (symbol-name (class-name (class-of rack)))
            (length (ignore-errors (eikonal.clim:sheet-children rack))))
    (eikonal.clim:map-over-sheets
     (lambda (s)
       (when (editor-text-pane-p s frame) (incf n)))
     top)
    (format t "~&@@@ 文本窗格数=~a windows=~a~%" n
            (length (eikonal.esclados.frame:windows frame)))))

(defun dump-tree ()
  (on-frame-result #'dump-all *frame*)
  (sleep 1))

(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-eikonal *frame*))
(start-eikonal)
(sleep 2)

(format t "~&@@@===== 单块 =====~%")
(dump-tree)
(on-frame-result (lambda () (eikonal.editor.base::split-window-in-frame *frame* :vertical)) *frame*)
(sleep 2)
(format t "~&@@@===== 上下分 =====~%")
(dump-tree)
(on-frame-result (lambda () (eikonal.editor.base::delete-other-windows-in-frame *frame*)) *frame*)
(sleep 2)
(format t "~&@@@===== 再收成一块 =====~%")
(dump-tree)

(format t "~&@@@DONE~%")
(finish-output)
