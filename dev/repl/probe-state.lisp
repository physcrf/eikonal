;;; 常驻 REPL 探针：打印当前文本窗格的行数、第 0 行 item 数、布局高度与窗格区域。
;;;   ./repl-eval.sh probe-state.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(on-frame-result
 (lambda ()
   (let* ((pane (find-text-pane))
          (view (eikonal.clim:stream-default-view pane))
          (cv (eikonal.editor.base:eikonal.view view))
          (buffer (eikonal.base:buffer (eikonal.base:analyzer cv))))
     (list :lines (eikonal.cluffer:line-count buffer)
           :line0 (eikonal.cluffer:item-count (eikonal.cluffer:find-line buffer 0))
           :layout-height (eikonal.editor.base:view-layout-height view)
           :pane-region (multiple-value-list (eikonal.clim:sheet-region pane))))))
