;;; 审计：可编辑 document 窗口的 frame/display 接线（SDL 离屏）。
;;;
;;; 验证 OPEN-DOCUMENT-EDITOR 真的建出 frame/pane，display 用节点布局量出
;;; 内容，光标在页面上有位置；命令层（不是直接调编辑原语）能把字符写回
;;; 缓冲区并撤销。像素级布局在 check-typeset-surface / check-render-nodes 里验。
;;;
;;; WB1：真实窗口里的词位移（C-左/右、C-S-左/右、M-@、M-d/M-BS）也在这里验 ——
;;; 数据层边界矩阵在 check-word-motion，这里只验命令真的作用在屏幕上那根光标上。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-editor-window.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; T8：窗口只剩 typeset 路径，本审计不再关开关。

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame)))

(let* ((buffer (make-buffer "abc"))
       (frame (eikonal.editor.base:open-document-editor buffer))
       (pane (eikonal.editor.base::document-editor-pane frame)))
  (unwind-protect
       (progn
         (check "可编辑 document 窗口建起来了"
                (typep frame 'eikonal.editor.base::document-editor)
                (format nil "~s" (type-of frame)))
         (check "窗口的源就是那个缓冲区（不是副本）"
                (eq (eikonal.editor.base::document-editor-source frame) buffer))
         (check "窗口标题取缓冲区名"
                (equal (eikonal.clim:frame-pretty-name frame)
                       (eikonal.esclados.utils:name buffer)))
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base::document-editor-pane frame)))
                         (and pane
                              (eikonal.clim:frame-panes frame)
                              (plusp
                               (eikonal.editor.base::document-editor-pane-content-height
                                pane)))))
                     :seconds 15)
         (setf pane (eikonal.editor.base::document-editor-pane frame))
         (check "display function 量出了内容高度"
                (plusp (eikonal.editor.base::document-editor-pane-content-height
                        pane))
                (format nil "~s"
                        (eikonal.editor.base::document-editor-pane-content-height
                         pane)))
         (check "display 留下了 typeset 行"
                (let ((layout (eikonal.editor.base::document-editor-pane-layout
                               pane)))
                  (and layout
                       (plusp (length (eikonal.typesetting:layout-lines
                                       layout)))))
                (format nil "~s"
                        (eikonal.editor.base::document-editor-pane-layout pane)))
         (check "光标初始在 (0,0) 且有像素位置"
                (multiple-value-bind (x y ascent descent)
                    (eikonal.editor.base::document-surface-caret-pixels
                     pane
                     (eikonal.editor.base::document-editor-pane-layout pane)
                     0 0)
                  (and x y (plusp ascent) (>= descent 0))))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-insert #\X))
         (check "插入命令把字符写回缓冲区"
                (string= (eikonal.base:buffer-text buffer) "Xabc")
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (check "插入命令推进窗口光标"
                (multiple-value-bind (index offset)
                    (eikonal.editor.base::document-editor-caret-clamped pane)
                  (and (eql index 0) (eql offset 1)))
                (format nil "~a/~a"
                        (eikonal.editor.base::document-editor-pane-caret-node
                         pane)
                        (eikonal.editor.base::document-editor-pane-caret-offset
                         pane)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-undo))
         (check "撤销命令还原缓冲区"
                (string= (eikonal.base:buffer-text buffer) "abc")
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         ;; 回车 / C-k / C-w / C-y：不再落到 Cluffer 的旧命令上。
         (eikonal.editor.base:document-surface-set-caret
          pane (eikonal.document:make-document-position 0 1))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-newline))
         (check "surface 回车插入换行"
                (string= (eikonal.base:buffer-text buffer) (format nil "a~%bc"))
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (eikonal.editor.base:document-surface-set-caret
          pane (eikonal.document:make-document-position 1 0))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-kill-line))
         (check "surface C-k 杀到行尾"
                (string= (eikonal.base:buffer-text buffer) "a")
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (let ((eikonal.clim:*application-frame* frame)
               (eikonal.editor.base::*clipboard-text-provider* (lambda () nil)))
           (eikonal.editor.base::com-document-editor-yank))
         (check "surface C-y 粘回杀掉的文本"
                (string= (eikonal.base:buffer-text buffer) (format nil "a~%bc"))
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (eikonal.editor.base:document-surface-set-selection
          pane
          (eikonal.document:make-document-range
           (eikonal.document:make-document-position 0 0)
           (eikonal.document:make-document-position 0 1)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-kill-region))
         (check "surface C-w 杀掉选区"
                (string= (eikonal.base:buffer-text buffer)
                         (format nil "~%bc"))
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (let ((eikonal.clim:*application-frame* frame)
               (eikonal.editor.base::*clipboard-text-provider* (lambda () nil)))
           (eikonal.editor.base::com-document-editor-yank))
         (check "surface C-y 粘回选区"
                (string= (eikonal.base:buffer-text buffer)
                         (format nil "a~%bc"))
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-undo))
         (check "surface C-x u 可撤销"
                (not (string= (eikonal.base:buffer-text buffer)
                              (format nil "a~%bc")))
                (format nil "~s" (eikonal.base:buffer-text buffer))))
    (close-frame frame)
    (sleep 0.5)))

;;; WB1 Stage 2：真实窗口里 C-左/右、C-S-右、M-@、M-d、M-BS 走同一条词边界。
;;; 中文按字停（不再整句跳），移动与删词用同一个 `DOCUMENT-WORD-RANGE`。
(let* ((buffer (make-buffer "今天天气很好，我们出去走走。"))
       (frame (eikonal.editor.base:open-document-editor buffer)))
  (unwind-protect
       (progn
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base::document-editor-pane frame)))
                         (and pane
                              (eikonal.clim:frame-panes frame)
                              (plusp
                               (eikonal.editor.base::document-editor-pane-content-height
                                pane)))))
                     :seconds 15)
         (let ((pane (eikonal.editor.base::document-editor-pane frame)))
           (labels ((document ()
                      (eikonal.base:session-document
                       (eikonal.editor.base::document-editor-session frame)))
                    (flat ()
                      (eikonal.editor.base::document-surface-flat-position
                       (document) (eikonal.editor.base::document-surface-caret pane)))
                    (goto-flat (offset)
                      (eikonal.editor.base:document-surface-set-caret
                       pane (eikonal.editor.base::document-surface-position-from-flat
                             (document) offset)))
                    (run (thunk)
                      (let ((eikonal.clim:*application-frame* frame))
                        (funcall thunk)))
                    (selection-flats ()
                      (let ((range (eikonal.editor.base::document-surface-selection pane)))
                        (when (and range
                                   (not (eikonal.document:range-empty-p range)))
                          (list
                           (eikonal.editor.base::document-surface-flat-position
                            (document) (eikonal.document:document-range-start range))
                           (eikonal.editor.base::document-surface-flat-position
                            (document) (eikonal.document:document-range-end range)))))))
             (goto-flat 0)
             (run (lambda () (eikonal.editor.base::com-motion-word-forward)))
             (check "窗口 C-右 在中文里只走一个字" (eql (flat) 1)
                    (format nil "flat=~s" (flat)))
             (goto-flat 5)
             (run (lambda () (eikonal.editor.base::com-motion-word-backward)))
             (check "窗口 C-左 在中文里只退一个字" (eql (flat) 4)
                    (format nil "flat=~s" (flat)))
             (goto-flat 1)
             (run (lambda () (eikonal.editor.base::com-motion-mark-word)))
             (check "窗口 M-@ 的选区就是 C-右 的那一步"
                    (equal (selection-flats) (list 1 2))
                    (format nil "selection=~s" (selection-flats)))
             (eikonal.editor.base:document-surface-clear-mark pane)
             (goto-flat 1)
             (run (lambda () (eikonal.editor.base::com-motion-word-extend :forward)))
             (run (lambda () (eikonal.editor.base::com-motion-word-extend :forward)))
             (check "窗口 C-S-右 按词扩选（两次 = 两个汉字）"
                    (equal (selection-flats) (list 1 3))
                    (format nil "selection=~s" (selection-flats)))
             (eikonal.editor.base:document-surface-clear-mark pane)
             (goto-flat 0)
             (run (lambda () (eikonal.editor.base::com-document-editor-kill-word)))
             (check "窗口 M-d 只删一个字"
                    (string= (eikonal.base:buffer-text buffer)
                             "天天气很好，我们出去走走。")
                    (format nil "~s" (eikonal.base:buffer-text buffer)))
             (goto-flat 1)
             (run (lambda () (eikonal.editor.base::com-document-editor-erase-word)))
             (check "窗口 M-BS 只删一个字"
                    (string= (eikonal.base:buffer-text buffer)
                             "天气很好，我们出去走走。")
                    (format nil "~s" (eikonal.base:buffer-text buffer))))))
    (close-frame frame)
    (sleep 0.5)))

(report-audit :label "检查")
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
