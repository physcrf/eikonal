;;; check-formula-retained-translation.lisp --- retained page 平移后公式字形必须跟着走。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-formula-retained-translation.lisp
;;;
;;; 用户 2026-12-21 截图：滚动/点一下左键后公式从行内脱落，文字留出空档；光标进入
;;; 公式时 direct display 又能把它画出来，移开后 retained replay 又把它画到旧位置。
;;; 根因不是排版或字体，而是 OUTLINE-CONTOURS-OUTPUT-RECORD 的轮廓存的是录制时的
;;; 坐标；retained page 平移只改 OUTPUT-RECORD-POSITION，这个自定义 replay 原来
;;; 只用了父 offset，没有把记录自己的位置增量算进去。文字（标准 record）走了，
;;; 公式留在原地或落到别的行。
;;;
;;; 这个探针开一页 100 段的公式文档，滚动 45px（留在同一 retained page 内），再
;;; 强制一次 document-surface-refresh（左键点击的 :refresh :full 走同一条 retained
;;; replay），然后读取镜像，检查一个可见公式的新 layout 框里仍有字形墨迹。
;;; 修复前该框是白的（公式在 45px 前的位置），修复后应有墨。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-formula-retained-state-~a/"
              (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun dark-pixel-p (pixel)
  (and (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun count-dark-pixels (snapshot rect)
  (let* ((pixels (getf snapshot :pixels))
         (width (getf snapshot :width))
         (height (getf snapshot :height))
         (x1 (max 0 (floor (first rect))))
         (y1 (max 0 (floor (second rect))))
         (x2 (min width (ceiling (third rect))))
         (y2 (min height (ceiling (fourth rect)))))
    (list :rect (list x1 y1 x2 y2)
          :count (loop for y from y1 below y2
                       sum (loop for x from x1 below x2
                                 count (dark-pixel-p (aref pixels y x)))))))

(defun visible-formula-boxes (pane)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (seen (make-hash-table :test #'eq))
         (out '()))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore bx by line))
       (when (typep box 'eikonal.typesetting.clim:typeset-object-box)
         (let ((object (eikonal.typesetting.clim:typeset-object-box-object box)))
           (when (and (typep object 'eikonal.math:formula)
                      (not (gethash object seen)))
             (setf (gethash object seen) t)
             (let ((rect (eikonal.editor.surface:document-surface-inline-object-rect
                          pane object)))
               (when rect (push (cons object rect) out))))))))
    (nreverse out)))

(defun formula-retained-result (pane)
  (eikonal.editor.surface:document-surface-scroll-to pane 45)
  ;; 左键点击走 DOCUMENT-SURFACE-APPLY-CARET :REFRESH :FULL；这里直接触发同一个
  ;; retained page replay，把这个 bug 的触发条件单独拿出来。
  (eikonal.editor.surface:document-surface-refresh pane)
  (let* ((top (eikonal.clim:frame-top-level-sheet *frame*))
         (transform (eikonal.clim:sheet-delta-transformation pane top))
         (pane-height (round (eikonal.clim:bounding-rectangle-height pane)))
         (formulas (visible-formula-boxes pane))
         ;; 取**最上面**那个可见公式。它上面没有别的公式可以因为错位而补进
         ;; 它的框里，所以框里有没有墨能直接区分“自己的字形还在”与“被别的
         ;; 行公式盖住”。取中间公式会被上一行错位的同形公式骗过。
         (candidate
           (find-if (lambda (entry)
                      (multiple-value-bind (x1 y1 x2 y2)
                          (eikonal.clim:bounding-rectangle* (cdr entry))
                        (declare (ignore x1 x2))
                        (and (> y1 1) (< y2 (- pane-height 40)))))
                    formulas))
         (pane-rect (and candidate (cdr candidate)))
         (mirror-rect
           (and pane-rect
                (multiple-value-bind (x1 y1 x2 y2)
                    (eikonal.clim:bounding-rectangle* pane-rect)
                  (multiple-value-bind (tx1 ty1)
                      (eikonal.clim:transform-position transform x1 y1)
                    (multiple-value-bind (tx2 ty2)
                        (eikonal.clim:transform-position transform x2 y2)
                      (list tx1 ty1 tx2 ty2))))))
         (snapshot (eikonal.editor.platform::%copy-frame-mirror *frame*)))
    (list :formula-count (length formulas)
          :pane-rect (and pane-rect
                          (multiple-value-list
                           (eikonal.clim:bounding-rectangle* pane-rect)))
          :mirror-rect mirror-rect
          :snapshot-size (list (getf snapshot :width) (getf snapshot :height))
          :dark (and mirror-rect (count-dark-pixels snapshot mirror-rect)))))

(let* ((temp-dir (merge-pathnames
                  (format nil "eikonal-formula-retained-~a/" (random 1000000))
                  (uiop:temporary-directory)))
       (document-path (merge-pathnames "formula.eikon" temp-dir)))
  (ensure-directories-exist temp-dir)
  (with-open-file (out document-path :direction :output :if-exists :supersede
                                       :external-format :utf-8)
    (format out "(preamble :version 1 :requires (\"eikonal.math\") :title \"Retained formula\")~%")
    (format out "(document~%")
    (dotimes (i 100)
      (format out "  (block :paragraph (list \"Paragraph ~d has inline \"~%" i)
      (format out "    (eikonal.math:math (eikonal.math:seq #\\x #\\= 1) :style :inline)~%")
      (format out "    \" and trailing text after the formula for this line.\"))~%"))
    (format out ")~%"))
  (unwind-protect
       (progn
         (setf *process*
               (eikonal.clim.sys:make-process
                (lambda ()
                  (setf *frame* (eikonal.editor.api:make-editor-frame))
                  (eikonal.clim:run-frame-top-level *frame*))
                :name "formula retained translation probe"))
         (check "离屏 editor frame 起来"
                (and (wait-until (lambda ()
                                   (and *frame*
                                        (eikonal.editor.api:editor-window *frame*))))
                     (wait-until (lambda ()
                                   (ignore-errors (eikonal.clim:frame-panes *frame*))))
                     (wait-until (lambda ()
                                   (eq (ignore-errors
                                        (eikonal.clim:frame-state *frame*))
                                       :enabled)))))
         (eikonal.editor.platform:editor-call-on-frame
          *frame*
          (lambda ()
            (let ((eikonal.clim:*application-frame* *frame*))
              (eikonal.editor.base::open-path (namestring document-path))))
          :seconds 60)
         (sleep 0.5)
         (let ((result
                 (eikonal.editor.platform:editor-call-on-frame
                  *frame*
                  (lambda ()
                    (formula-retained-result
                     (eikonal.editor.api:frame-main-surface-pane *frame*)))
                  :seconds 60)))
           (format t "~&@@@ 结果 = ~s~%" result)
           (check "页里有可见公式" (plusp (getf result :formula-count)))
           (check "retained replay 后公式字形仍在新的 layout 框内"
                  (and (getf result :dark)
                       (plusp (getf (getf result :dark) :count)))
                  (format nil "dark=~s rect=~s"
                          (getf (getf result :dark) :count)
                          (getf result :mirror-rect)))))
    (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
    (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*)))
    (ignore-errors (uiop:delete-directory-tree temp-dir :validate t))))

(format t "~&@@@ 公式 retained 平移探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
