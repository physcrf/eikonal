;;; check-caret-display-formula.lisp --- 行间（display）公式两侧的「光标在公式外面」停靠位。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-display-formula.lisp
;;;
;;; 用户 2026-12-15：光标进入行间数学环境，最左边是粗光标，遮住了公式最左边的字符；
;;; 随后纠正：行间公式最左边和最右边应该有个位置表明光标在公式外面，现在是光标直接
;;; 进入公式环境了。
;;;
;;; 契约：
;;;   * 公式节点这个缝隙有两个停靠位：左缘（side NIL）和右缘（side :AFTER）；
;;;   * 从文字走进行间公式只停在边界位（不自动进公式），再按一次同方向才进入；
;;;   * 公式内部到边退出停回边界位，不跳到下一段行首；
;;;   * 边界位的光标是 2px 细竖条，不是 blank-caret-width 的实心方块；
;;;   * display 换行后，落点行首的光标不是 2px（公式不在本行）。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-display-formula-mode
    (:description "Probe display formula caret" :lighter "PDF"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-display-formula-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun brief (caret)
  (if (listp caret)
      (format nil "i=~a o=~a int=~a side=~a x=~,2f w=~a"
              (getf caret :index) (getf caret :offset) (getf caret :internal)
              (getf caret :side) (or (getf caret :x) -1) (getf caret :width))
      (format nil "~s" caret)))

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
                  (and pane (eikonal.editor.surface:document-surface-session pane)
                       (eikonal.editor.surface:document-surface-layout pane))))))

(defun display-formula-document ()
  "文字 + 行间公式 + 文字：行间公式独占视觉行。"
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1) :style :display)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defvar *probe-frame* nil)
(defvar *probe-document* nil)

(defun probe-caret (pane)
  "当前光标的可观察状态：位置、侧、internal（对象接管时光标在对象内部）、x、宽度。"
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent w)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (declare (ignore y))
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :internal (and caret (eikonal.document:document-position-internal caret))
            :side (eikonal.editor.surface:document-surface-caret-affinity pane)
            :x x :width w
            :blank (eikonal.editor.surface:document-surface-blank-caret-width
                    pane ascent descent)))))

(defun seed-caret (session pane index offset)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset)
        (eikonal.editor.surface:document-surface-caret-affinity pane) nil)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (let ((eikonal.clim:*application-frame* *probe-frame*)
        (eikonal.math::*formula-edit-document* *probe-document*))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun outside-p (caret)
  (and caret
       (= 1 (getf caret :index))
       (zerop (getf caret :offset))
       (null (getf caret :internal))))

(defun object-box-width (pane)
  "公式这一行里行内对象盒的宽度（右缘停靠位 = 左缘 + 盒宽 + 间隙）。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (line (eikonal.typesetting:layout-line-index
                layout (eikonal.document:make-document-position 1 0)))
         (line-box (and line (eikonal.typesetting:content-line-line line))))
    (when line-box
      (eikonal.typesetting:ensure-line-boxes layout line-box)
      (let ((box (find-if (lambda (b)
                            (typep b 'eikonal.typesetting.clim:typeset-object-box))
                          (eikonal.typesetting:line-box-boxes line-box))))
        (and box (eikonal.typesetting:box-width box))))))

(multiple-value-bind (document formula) (display-formula-document)
  (declare (ignore formula))
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-display-formula-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "display formula caret")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame
                 *probe-document* document)
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (on-object (seed-caret session pane 1 0))
                  (text-cell (seed-caret session pane 0 0))
                  (after-object (seed-caret session pane 2 0)))
             (check "公式节点上的光标是默认半角字符宽（不是 2px 细条）"
                    (and (eql (getf on-object :width) (getf on-object :blank))
                         (> (getf on-object :width) 2))
                    (brief on-object))
             (check "普通文字格的光标仍是字符格宽（不是 2px 窄条）"
                    (and (plusp (getf text-cell :width))
                         (not (eql 2 (getf text-cell :width))))
                    (brief text-cell))
             (check "display 换行后的行首光标不是 2px（公式不在本行）"
                    (not (eql 2 (getf after-object :width)))
                    (brief after-object))

             ;; ---- 公式左缘：光标在公式外面 ----
             (seed-caret session pane 0 0)
             (let* ((left (press pane :right))
                    (inside (press pane :right)))
               (check "从左边来：先停在公式左缘（光标在公式外面，不进公式）"
                      (and (outside-p left) (null (getf left :side)))
                      (brief left))
               (check "左缘是默认半角字符宽（不是 2px 细竖条）"
                      (and (eql (getf left :width) (getf left :blank))
                           (> (getf left :width) 2))
                      (brief left))
               (check "在左缘再按一次右键才进入公式环境"
                      (not (null (getf inside :internal)))
                      (brief inside))
               ;; 走到公式末尾再按一次：退出停在公式右缘（光标在公式外面）
               (let ((out nil))
                 (dotimes (i 12)
                   (setf out (press pane :right))
                   (when (outside-p out) (return)))
                 (check "从公式内部往右退出：停在公式右缘（光标在公式外面）"
                        (and (outside-p out) (eq :after (getf out :side)))
                        (brief out))
                 (check "右缘在左缘右边（对象盒右侧之外）"
                        (let ((width (object-box-width pane)))
                          (and (getf out :x) (getf left :x) width
                               (>= (getf out :x) (+ (getf left :x) width))))
                        (format nil "lx=~,2f rx=~,2f boxw=~,2f"
                                (getf left :x) (getf out :x) (object-box-width pane)))
                 ;; 擦除/重画矩形必须覆盖真实绘制的右缘细光标；否则增量重画把
                 ;; 损坏区算到对象左缘，屏幕上根本停不出这个位置（用户 2026-12-15）。
                 (check "右缘停靠位的光标矩形覆盖真实右缘细光标（不是对象左缘）"
                        (let* ((rect (eikonal.editor.surface::document-surface-caret-rect pane))
                               (x1 (and rect (eikonal.clim:bounding-rectangle-min-x rect)))
                               (x2 (and rect (eikonal.clim:bounding-rectangle-max-x rect)))
                               (mx (getf out :x)))
                          (and rect mx (< x1 mx) (<= mx x2)
                               (< (- x2 x1) 40)))
                        (format nil "metrics-x=~,2f rect=~s"
                                (getf out :x)
                                (let ((rect (eikonal.editor.surface::document-surface-caret-rect pane)))
                                  (and rect (multiple-value-list
                                             (eikonal.clim:bounding-rectangle* rect))))))
                 (let ((next (press pane :right)))
                   (check "从右缘再按右键：走到下一个缝隙（下一段行首）"
                          (and next (= 2 (getf next :index))
                               (zerop (getf next :offset))
                               (null (getf next :side)))
                          (brief next))
                   ;; ---- 公式右缘：从右边回来也先停在公式外面 ----
                   (let* ((back (press pane :left))
                          (in2 (press pane :left)))
                     (check "从右边回来：先停在公式右缘（光标在公式外面，不进公式）"
                            (and (outside-p back) (eq :after (getf back :side)))
                            (brief back))
                     (check "在右缘再按一次左键才进入公式环境"
                            (not (null (getf in2 :internal)))
                            (brief in2))
                     (let ((out2 nil))
                       (dotimes (i 12)
                         (setf out2 (press pane :left))
                         (when (outside-p out2) (return)))
                       (check "从公式内部往左退出：停在公式左缘（光标在公式外面）"
                              (and (outside-p out2) (null (getf out2 :side)))
                              (brief out2)))))))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ CARET-DISPLAY-FORMULA：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-DISPLAY-FORMULA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-DISPLAY-FORMULA-FAILED~%") (uiop:quit 1)))
