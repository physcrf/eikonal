;;; 常驻 REPL 探针：分区的分与合，量每块文本窗格在窗口坐标里的位置。
;;;
;;; 用途：GUI.LISP 里给 split rack 留了一个「标签栏高度」的 Y 偏移（WINDOWS.LISP 的
;;; PLACE-WINDOWS），这个探针就是确认那笔改动没有把分区摆错——各块应该在 y=83
;;; （= 菜单栏 29 + 标签栏 54）起、并且左右两块等高。
;;;
;;;   ./repl-eval.sh probe-split.lisp
(cl:in-package #:cl-user)

(defun probe-region (sheet)
  (multiple-value-bind (x y) (eikonal.clim:transform-position
                              (eikonal.clim:sheet-native-transformation sheet) 0 0)
    (list (round x) (round y)
          (round (eikonal.clim:bounding-rectangle-width sheet))
          (round (eikonal.clim:bounding-rectangle-height sheet)))))

(defun probe-text-panes ()
  "每块文本窗格的位置 + frame 认到的窗口数（(FRAME:WINDOWS) 应当一样多）。"
  (on-frame-result
   (lambda ()
     (let ((frame *frame*) (rows '()))
       (eikonal.clim:map-over-sheets
        (lambda (sheet)
          (when (editor-text-pane-p sheet frame)
            (push (probe-region sheet) rows)))
        (eikonal.clim:frame-top-level-sheet frame))
       (list :panes (nreverse rows)
             :windows (length (eikonal.esclados.frame:windows frame)))))))

(format t "~&@@@单块 ~s~%" (probe-text-panes))
(on-frame-result (lambda () (eikonal.editor.base::split-window-in-frame *frame* :horizontal)))
(sleep 2)
(format t "~&@@@左右分 ~s~%" (probe-text-panes))
(on-frame-result (lambda () (eikonal.editor.base::delete-other-windows-in-frame *frame*)))
(sleep 2)
(format t "~&@@@收成一块 ~s~%" (probe-text-panes))
(on-frame-result (lambda () (eikonal.editor.base::split-window-in-frame *frame* :vertical)))
(sleep 2)
(format t "~&@@@上下分 ~s~%" (probe-text-panes))
(on-frame-result (lambda () (eikonal.editor.base::delete-other-windows-in-frame *frame*)))
(sleep 2)
(format t "~&@@@再收成一块 ~s~%" (probe-text-panes))
