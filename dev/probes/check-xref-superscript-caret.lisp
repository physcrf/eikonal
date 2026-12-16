;;; check-xref-superscript-caret.lisp --- 引用角标（作者单位 1,2）的上标渲染与光标覆盖。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-xref-superscript-caret.lisp
;;;
;;; 用户 2026-12-16：「作者名字后面的应该是上标……目前光标不能覆盖这些字符」
;;; 「eikon 文档里面的内容光标应该都能走上去。作者单位上标的 1,2,3,4,5,6 光标都无法覆盖」。
;;;
;;; 契约：
;;;   * `(xref "1" :superscript t :suffix ",")` 是文字型行内对象：盒宽按比例缩小，
;;;     绘制时加上分隔符逗号；
;;;   * 光标停在角标上时，光标格宽 = 对象盒宽（盖住整个 1,2），不是 2px 细竖条；
;;;   * 左右键能一格一格走上角标并继续前进，没有死按键。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ignore-errors (ql:quickload "eikonal.eikon" :silent t))
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-xref-caret-mode
    (:description "Probe xref superscript caret" :lighter "PXC"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-xref-caret-mode))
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
      (format nil "i=~a o=~a side=~a x=~,2f y=~,2f w=~,2f"
              (getf caret :index) (getf caret :offset) (getf caret :side)
              (or (getf caret :x) -1) (or (getf caret :y) -1)
              (or (getf caret :width) -1))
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

(defvar *probe-frame* nil)

(defun xref-document (&key superscript)
  "「AB 」+ 角标 1, + 角标 2 + 「 CD」；SUPERSCRIPT NIL 时两个角标都不上标。"
  (let ((x1 (eikonal.eikon:xref "1" :superscript superscript :suffix ","))
        (x2 (eikonal.eikon:xref "2" :superscript superscript)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "AB ")
                          (eikonal.document:make-inline-object x1)
                          (eikonal.document:make-inline-object x2)
                          (eikonal.document:make-text-run " CD")))
            x1 x2)))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent w)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :side (eikonal.editor.surface:document-surface-caret-affinity pane)
            :x x :y y :width w
            :height (and ascent descent (+ ascent descent))))))

(defun seed-caret (session pane index offset &optional side)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset)
        (eikonal.editor.surface:document-surface-caret-affinity pane) side)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (let ((eikonal.clim:*application-frame* *probe-frame*)
        (eikonal.math::*formula-edit-document* nil))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun object-rect (pane object)
  "行内对象 OBJECT 的盒 (values X WIDTH)。"
  (multiple-value-bind (x y width height)
      (eikonal.editor.surface::document-surface-object-layout-rect pane object)
    (declare (ignore y height))
    (values x width)))

(defun open-probe-session (document title)
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-xref-caret-mode))
         (frame (eikonal.editor.surface:open-document-session session :title title)))
    (setf *probe-frame* frame)
    (values session frame)))

;;; ---------------------------------------------------------------------------
;;; 1) 上标 + 光标覆盖
;;; ---------------------------------------------------------------------------
(multiple-value-bind (document x1 x2) (xref-document :superscript t)
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-xref-caret-mode))
         (frame (eikonal.editor.surface:open-document-session session :title "xref caret")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame)
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (rect-x nil) (rect-w nil))
             (multiple-value-setq (rect-x rect-w) (object-rect pane x1))
             (check "角标对象是文字型行内对象（光标格应盖住它）"
                    (eikonal.typesetting.clim:inline-object-caret-cover-p x1))
             (check "分隔符折进渲染文字"
                    (and (equal "," (eikonal.eikon::cross-reference-suffix x1))
                         (let ((text (eikonal.eikon::cross-reference-render-text x1)))
                           (and (> (length text) 1)
                                (char= #\, (char text (1- (length text)))))))
                    (eikonal.eikon::cross-reference-render-text x1))
             ;; ---- 光标停在角标上：块宽 = 对象盒宽 ----
             (let ((on (seed-caret session pane 1 0)))
               (check "光标停在角标上：块宽 = 对象盒宽（不是 2px 细竖条）"
                      (and rect-w (> rect-w 4.0)
                           (getf on :width)
                           (< (abs (- (getf on :width) rect-w)) 1.0))
                      (format nil "caret=~a rect-w=~,2f" (brief on) rect-w))
               (check "光标块盖住整个角标（左边对齐对象盒左缘）"
                      (and rect-x (getf on :x)
                           (let ((lx (eikonal.editor.surface::document-surface-pane-x->layout-x
                                      (getf on :x) pane)))
                             (< (abs (- lx rect-x)) 1.0)))
                      (format nil "caret-x=~,2f rect-x=~,2f"
                              (getf on :x) rect-x)))
             ;; ---- 左右键能走上角标并继续走 ----
             (seed-caret session pane 0 2)
             (let ((on (press pane :right)))
               (check "从文本按右走相邻标（光标走得上内容对象）"
                      (and on (= 1 (getf on :index)) (zerop (getf on :offset)))
                      (brief on))
               (let ((after (press pane :right)))
                 (check "角标上再按右：走到角标右缘停靠位（不是死按键）"
                        (and after
                             (or (> (getf after :index) 1)
                                 (and (getf on :x) (getf after :x)
                                      (> (getf after :x) (+ (getf on :x) 2.0)))))
                        (brief after))
                 (check "角标右缘停靠位的光标不是对象宽方块（不盖住后面的文字）"
                        (and after (getf after :width) rect-w
                             (< (getf after :width) rect-w))
                        (brief after))
                 (let ((in2 (press pane :right)))
                   (check "再按右走过第一个角标"
                          (and in2 (>= (getf in2 :index) 2))
                          (brief in2)))))
             (seed-caret session pane 3 0)
             (let ((back (press pane :left)))
               (check "从右侧文本按左：回到第二个角标"
                      (and back (= 2 (getf back :index)) (zerop (getf back :offset)))
                      (brief back)))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

;;; ---------------------------------------------------------------------------
;;; 2) 上标盒比正常字号小
;;; ---------------------------------------------------------------------------
(let (super-w plain-w)
  (multiple-value-bind (document x1) (xref-document :superscript t)
    (let* ((session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-xref-caret-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "xref super")))
      (unwind-protect
           (progn
             (wait-session frame)
             (setf *probe-frame* frame)
             (multiple-value-bind (x w) (object-rect (frame-pane frame) x1)
               (declare (ignore x))
               (setf super-w w)))
        (ignore-errors (eikonal.clim:frame-exit frame))
        (sleep 0.2))))
  (multiple-value-bind (document x1) (xref-document :superscript nil)
    (let* ((session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-xref-caret-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "xref plain")))
      (unwind-protect
           (progn
             (wait-session frame)
             (setf *probe-frame* frame)
             (multiple-value-bind (x w) (object-rect (frame-pane frame) x1)
               (declare (ignore x))
               (setf plain-w w)))
        (ignore-errors (eikonal.clim:frame-exit frame))
        (sleep 0.2))))
  (check "上标角标盒比同字号的正常角标窄（按比例缩小）"
         (and super-w plain-w (> plain-w 0)
              (< super-w (* 0.85 plain-w)))
         (format nil "super=~,2f plain=~,2f" super-w plain-w)))

;;; ---------------------------------------------------------------------------
;;; 4) 真实作者行的形状：「Chu Guo」+ 角标 1, + 角标 2 + 「, Zhijie Sun」+ 角标 3
;;;    —— 文字末尾紧跟角标（没有尾随空格）；点击/行尾落在文字末尾（offset = len）
;;;    时也要盖住角标，且按键不能跳过第一个角标（main_v2.eikon 作者行，用户 2026-12-16）。
;;; ---------------------------------------------------------------------------
(defun author-line-document ()
  (let ((x1 (eikonal.eikon:xref "1" :superscript t :suffix ","))
        (x2 (eikonal.eikon:xref "2" :superscript t))
        (x3 (eikonal.eikon:xref "3" :superscript t :suffix ",")))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "AB")
                          (eikonal.document:make-inline-object x1)
                          (eikonal.document:make-inline-object x2)
                          (eikonal.document:make-text-run ", CD")
                          (eikonal.document:make-inline-object x3)))
            x1 x2 x3)))

(multiple-value-bind (document x1 x2) (author-line-document)
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-xref-caret-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "author line")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame)
           (check "作者行 frame/session 就绪" (wait-session frame))
           (let ((pane (frame-pane frame))
                 (rect-x nil) (rect-w nil))
             (setf *probe-frame* frame)
             (multiple-value-setq (rect-x rect-w) (object-rect pane x1))
             (let ((on (seed-caret session pane 1 0)))
               (check "作者行：光标压在角标 1 上块宽 = 对象盒宽"
                      (and rect-w (> rect-w 4.0)
                           (getf on :width)
                           (< (abs (- (getf on :width) rect-w)) 1.0))
                      (format nil "~a rect-w=~,2f" (brief on) rect-w)))
             ;; 上标的光标块要贴住角标本身：比整行矮，且顶部抬到行顶之上
             ;; （用户 2026-12-16：盖是盖住了，但整行高、贴不住上标）。
             (let* ((text-on (seed-caret session pane 0 0))
                    (line-h (getf text-on :height))
                    (on (seed-caret session pane 1 0)))
               (check "角标 1 上光标块贴住上标（比整行矮，顶部抬到行顶之上）"
                      (and line-h (> line-h 0)
                           (getf on :height)
                           (< (getf on :height) (* 0.85 line-h))
                           (getf on :y)
                           (< (getf on :y) (- (getf text-on :y) 1.0)))
                      (format nil "super-h=~,2f super-y=~,2f line-h=~,2f text-y=~,2f"
                              (or (getf on :height) 0) (or (getf on :y) 0)
                              line-h (or (getf text-on :y) 0))))
             ;; 文字末尾（offset = 2 = 「AB」长度）：点击在 B 之后、紧贴角标
             (let ((on (seed-caret session pane 0 2)))
               (check "文字末尾紧邻角标：光标块盖住角标（块宽 = 对象盒宽，不是 2px 细条）"
                      (and rect-w (> rect-w 4.0)
                           (getf on :width)
                           (< (abs (- (getf on :width) rect-w)) 1.0))
                      (format nil "~a rect-w=~,2f" (brief on) rect-w))
               (check "文字末尾紧邻角标：光标块左缘对齐角标盒左缘"
                      (and rect-x (getf on :x)
                           (let ((lx (eikonal.editor.surface::document-surface-pane-x->layout-x
                                      (getf on :x) pane)))
                             (< (abs (- lx rect-x)) 1.0)))
                      (format nil "caret-x=~,2f rect-x=~,2f" (getf on :x) rect-x)))
             ;; 从文字里按右：先到角标 1（index 1），再到角标 2（index 2），不跳号
             (seed-caret session pane 0 1)
             (let* ((walk (loop repeat 4 collect (press pane :right)))
                    (on1 (first walk)))
               (format t "~&@@@ 作者行走右轨迹：~{~a~^ -> ~}~%" (mapcar #'brief walk))
               (check "文字里按右：下一步落在角标 1（不跳过）"
                      (and on1 (= 1 (getf on1 :index)) (zerop (getf on1 :offset)))
                      (brief on1))
               (check "角标 1 上继续按右：不跳过角标 2（最多经对象右缘停靠位再落到角标 2）"
                      (let ((hit (find-if (lambda (on) (= 2 (getf on :index)))
                                          (rest walk))))
                        (and hit (zerop (getf hit :offset))))
                      (format nil "~{~a~^ -> ~}" (mapcar #'brief walk))))
             ;; 从文字末尾按右：先停在角标 1（光标此刻正压在角标 1 上），再按右到角标 2
             (seed-caret session pane 0 2)
             (let ((r1 (press pane :right))
                   (r2 nil) (l1 nil) (l2 nil))
               (check "文字末尾按右：先落在角标 1（不越过它）"
                      (and r1 (= 1 (getf r1 :index)) (zerop (getf r1 :offset)))
                      (brief r1))
               (setf r2 (press pane :right))
               (check "角标 1 上再按右：落在角标 2"
                      (and r2 (= 2 (getf r2 :index)) (zerop (getf r2 :offset)))
                      (brief r2))
               (setf l1 (press pane :left))
               (check "从角标 2 按左：回到角标 1"
                      (and l1 (= 1 (getf l1 :index)) (zerop (getf l1 :offset)))
                      (brief l1))
               (seed-caret session pane 1 0)
               (setf l2 (press pane :left))
               (check "从角标 1 按左：回到文字里"
                      (and l2 (= 0 (getf l2 :index)) (= 1 (getf l2 :offset)))
                      (brief l2)))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ XREF-SUPERSCRIPT-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ XREF-SUPERSCRIPT-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ XREF-SUPERSCRIPT-CARET-FAILED~%") (uiop:quit 1)))
