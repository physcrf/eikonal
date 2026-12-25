;;; check-inline-formula-caret.lisp --- 行内（inline）公式两侧的光标。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-inline-formula-caret.lisp
;;;
;;; 用户 2026-12-15：「光标在行内公式两边表现异常」。
;;;
;;; 契约：
;;;   * 行内公式后面紧跟同一行文字时，对象后的缝隙就是右边界位：文本格就站在对象
;;;     右缘，不再右移 3px，也不再多出一个同x的 :AFTER 停靠位；
;;;   * 光标格不压到下一个光标位置（右缘文本格盖住自己的字，下一步按键真的移动）；
;;;   * 在公式右边的文本格按左直接进入公式；公式内部往右退出落在那个文本格；
;;;   * 左边界位（对象左缘）的细光标与公式盒垂直对齐：盒顶在行顶之下，不贴行顶。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-inline-formula-mode
    (:description "Probe inline formula caret" :lighter "PIF"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-inline-formula-mode))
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
      (format nil "i=~a o=~a int=~a side=~a x=~,2f y=~,2f w=~a h=~a"
              (getf caret :index) (getf caret :offset) (getf caret :internal)
              (getf caret :side) (or (getf caret :x) -1) (or (getf caret :y) -1)
              (getf caret :width) (getf caret :height))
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
(defvar *probe-document* nil)

(defun inline-formula-document ()
  "文字 + 行内公式 + 文字：公式和两侧文字在同一视觉行上。

探针用窄一些的分式（有高度、宽度小于旧 x=1），因为离屏文档窗的内容宽只有
几十像素；x=1 会把后面的“ cd”挤到下一行，测的就不再是对象旁光标。
"
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:frac (eikonal.math:var "x") 1) :style :inline)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "ab ")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run " cd")))
            formula)))

(defun probe-caret (pane)
  "当前光标的可观察状态：位置、侧、internal、x/y、宽、高。"
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent w)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :internal (and caret (eikonal.document:document-position-internal caret))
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
        (eikonal.math::*formula-edit-document* *probe-document*))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun object-box-width (pane)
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

(defun outside-p (caret)
  (and caret
       (= 1 (getf caret :index))
       (zerop (getf caret :offset))
       (null (getf caret :internal))))

(multiple-value-bind (document formula) (inline-formula-document)
  (declare (ignore formula))
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-inline-formula-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "inline formula caret")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame
                 *probe-document* document)
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (box-width (object-box-width pane))
                  (left-stop (seed-caret session pane 1 0))
                  (after-text (seed-caret session pane 2 0))
                  (after-next (press pane :right))
                  (text-before (seed-caret session pane 0 2)))
             (check "左边界位是 2px 细竖条"
                    (and (outside-p left-stop) (eql 2 (getf left-stop :width)))
                    (brief left-stop))
             ;; ---- 右边：对象后的文本格站在对象右缘 ----
             (check "公式后的第一个文本格贴着对象右缘（不再右移 3px）"
                    (and (getf left-stop :x) box-width (getf after-text :x)
                         (< (abs (- (getf after-text :x)
                                    (+ (getf left-stop :x) box-width)))
                            0.6))
                    (format nil "lx=~,2f boxw=~,2f tx=~,2f"
                            (getf left-stop :x) box-width (getf after-text :x)))
             (check "公式后第一个文本格没有盖到下一个光标位置"
                    (and (getf after-text :x) (getf after-text :width)
                         (getf after-next :x)
                         (<= (+ (getf after-text :x) (getf after-text :width))
                             (+ (getf after-next :x) 0.5)))
                    (format nil "x=~,2f w=~,2f nextx=~,2f"
                            (getf after-text :x) (getf after-text :width)
                            (getf after-next :x)))
             (check "公式后从 offset 0 到 offset 1 的光标步长等于那个空格格宽（不是 1px）"
                    (and (getf after-text :x) (getf after-next :x)
                         (getf after-text :width)
                         (<= (abs (- (- (getf after-next :x) (getf after-text :x))
                                     (getf after-text :width)))
                             1.5)
                         (> (- (getf after-next :x) (getf after-text :x)) 2.0))
                    (format nil "x0=~,2f x1=~,2f w=~,2f"
                            (getf after-text :x) (getf after-next :x)
                            (getf after-text :width)))
             ;; ---- 左边：边界停靠位的细光标与对象盒垂直对齐 ----
             (check "左边界细光标不贴行顶（与公式盒基线对齐）"
                    (and (getf text-before :y) (getf left-stop :y)
                         (> (getf left-stop :y) (+ (getf text-before :y) 2.0)))
                    (format nil "text-y=~,2f boundary-y=~,2f"
                            (getf text-before :y) (getf left-stop :y)))
             ;; ---- 公式右边：Left 进入公式，Right 退出落到文本格 ----
             (seed-caret session pane 2 0)
             (let ((in-from-right (press pane :left)))
               (check "在公式右边文本格按左直接进入公式环境（不是跳到公式左缘）"
                      (not (null (getf in-from-right :internal)))
                      (brief in-from-right)))
             ;; 从左边界位进公式，走到末尾再按一次右：退出落到公式后的文本格
             (seed-caret session pane 1 0)
             (let ((out nil))
               (dotimes (i 14)
                 (setf out (press pane :right))
                 (when (and out (null (getf out :internal)) (not (outside-p out)))
                   (return)))
               (check "从公式内部往右退出：落在公式后的第一个文本格（无重合的 :AFTER 停靠位）"
                      (and out (= 2 (getf out :index)) (zerop (getf out :offset))
                           (null (getf out :side)))
                      (brief out))
               (check "退出落点与直接定位到该文本格同x"
                      (and out (getf out :x) (getf after-text :x)
                           (< (abs (- (getf out :x) (getf after-text :x))) 0.6))
                      (format nil "out-x=~,2f text-x=~,2f"
                              (getf out :x) (getf after-text :x)))
               (let ((next (press pane :right)))
                 (check "退出后再按右键走到下一个字（不是只挪 1px）"
                        (and next (getf next :x) (getf out :x)
                             (> (- (getf next :x) (getf out :x)) 2.0))
                        (brief next))))
             ;; 左边界位往返：进去再退出来还停在对象左缘
             (seed-caret session pane 1 0)
             (let ((inside (press pane :right)))
               (check "左边界位按右进入公式" (not (null (getf inside :internal)))
                      (brief inside))
               (let ((out nil))
                 (dotimes (i 14)
                   (setf out (press pane :left))
                   (when (and out (null (getf out :internal))) (return)))
                 (check "公式内部往左退出：停在对象左缘的边界位"
                        (and (outside-p out) (null (getf out :side))
                             (getf out :x) (getf left-stop :x)
                             (< (abs (- (getf out :x) (getf left-stop :x))) 0.6))
                        (brief out))
                 (let ((prev (press pane :left)))
                   (check "左边界位再按左：回到前一个文字格"
                          (and prev (= 0 (getf prev :index))
                               (null (getf prev :internal)))
                          (brief prev)))))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ INLINE-FORMULA-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ INLINE-FORMULA-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ INLINE-FORMULA-CARET-FAILED~%") (uiop:quit 1)))
