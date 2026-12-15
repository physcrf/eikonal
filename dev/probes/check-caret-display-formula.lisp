;;; check-caret-display-formula.lisp --- 行间（display）公式左缘的光标宽度。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-display-formula.lisp
;;;
;;; 用户 2026-12-15：光标进入行间数学环境，最左边是粗光标，遮住了公式最左边的字符。
;;;
;;; 光标停在公式节点上（文档光标 (公式节点, 0)）时，surface 画的光标必须是 2px 窄条
;;; （`DOCUMENT-SURFACE-RESOLVE-CARET` 里「行内对象旁」那一档），不能是
;;; `DOCUMENT-SURFACE-BLANK-CARET-WIDTH` 的实心方块 —— 方块正好压在公式第一个字形上。
;;;
;;; 同时守两条边界：
;;;   * display 换行后，落点行首的光标不能因为「前一个节点是公式」被当成本行对象；
;;;   * 公式前面的文字末尾（紧挨公式那一格）仍是 2px 窄条。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun display-formula-document ()
  "文字 + 行间公式 + 文字：行间公式独占视觉行。"
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1) :style :display)))
    (values (eikonal.document:make-simple-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defun caret-width-at (session pane index offset)
  "把 caret 放到 (INDEX, OFFSET)，返回光标宽度和相邻判定。"
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset))
  (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
         (width nil))
    (when caret
      (setf width
            (multiple-value-bind (x y ascent descent w)
                (eikonal.editor.surface::document-surface-caret-metrics pane)
              (declare (ignore x y ascent descent))
              w)))
    (list :width width
          :caret caret
          :adjacent (eikonal.editor.surface::document-surface-inline-object-adjacent-p
                     pane)
          :on-line (eikonal.editor.surface::document-surface-object-on-caret-line-p
                    pane)
          :blank-width
          (multiple-value-bind (x y ascent descent)
              (eikonal.editor.surface::document-surface-caret-pixels
               pane (eikonal.editor.surface:document-surface-layout pane) 0 0 nil)
            (declare (ignore x y))
            (eikonal.editor.surface::document-surface-blank-caret-width
             pane ascent descent)))))

(multiple-value-bind (document formula) (display-formula-document)
  (declare (ignore formula))
  (let* ((session (eikonal.base:make-document-session document :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "display formula caret")))
    (unwind-protect
         (progn
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (on-object nil)
                  (text-cell nil)
                  (after-object nil))
             (setf on-object (caret-width-at session pane 1 0))
             (setf text-cell (caret-width-at session pane 0 0))
             (setf after-object (caret-width-at session pane 2 0))
             (check "光标在行间公式节点上：判为紧挨行内对象"
                    (getf on-object :adjacent)
                    (format nil "~s" on-object))
             (check "光标在行间公式节点上：对象在本行"
                    (getf on-object :on-line)
                    (format nil "~s" on-object))
             (check "光标在行间公式左缘：2px 窄条，不是实心方块"
                    (eql 2 (getf on-object :width))
                    (format nil "width=~s blank=~s"
                            (getf on-object :width)
                            (getf on-object :blank-width)))
             (check "普通文字格的光标仍是字符格宽（不是 2px 窄条）"
                    (and (plusp (getf text-cell :width))
                         (not (eql 2 (getf text-cell :width))))
                    (format nil "~s" text-cell))
             (check "display 换行后的行首光标不是 2px（公式不在本行）"
                    (not (eql 2 (getf after-object :width)))
                    (format nil "~s" after-object))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ CARET-DISPLAY-FORMULA：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-DISPLAY-FORMULA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-DISPLAY-FORMULA-FAILED~%") (uiop:quit 1)))
