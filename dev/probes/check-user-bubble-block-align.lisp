;;; check-user-bubble-block-align.lisp --- 结构化用户消息（右对齐气泡）里的块内容对齐。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-user-bubble-block-align.lisp
;;;
;;; 用户 2026-12-16：「当输入结构化内容的时候，蓝色气泡里面的内容会左对齐到面板边界」。
;;;
;;; 契约：
;;;   * 组右对齐（聊天用户消息的 :ALIGN :RIGHT + :GROUP）给整行挪的位移记在顶盒的
;;;     BOX-X 上（`%SHIFT-LINE-X`）；
;;;   * 顶层的结构盒（BLOCK-BOX/VBOX/HBOX）按 painter 的 X 当自己的左沿，自己不另加
;;;     BOX-X —— 所以行循环必须先把 BOX-X 并进 painter 的 X，否则块内容（引用块/列表/
;;;     代码块）画回版面左缘（X≈0），气泡却在右边；
;;;   * 叶盒（文字/对象）仍在自己的 PAINT-BOX 里加 BOX-X，不能重复偏移。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defvar *recorded-texts* nil)

;; SUBPAINTER 会造新的 TYPESET-PAINTER（丢掉子类），所以这里直接替换叶盒方法，
;; 只记 (TEXT . X)，不真的落笔（无 stream）。
(defmethod eikonal.typesetting.clim:paint-typeset-text
    ((painter eikonal.typesetting.clim:typeset-painter)
     (box eikonal.typesetting:text-box) x baseline)
  (declare (ignore painter baseline))
  (push (cons (eikonal.typesetting:text-box-string box) x) *recorded-texts*)
  box)

(defun painted-text-x (box)
  "按 PAINT-BOX 的坐标约定模拟 BOX 下第一个 TEXT-BOX 的 X（从版面左缘 0 起算）。

结构盒（VBOX/BLOCK-BOX/HBOX）把调用方给的 X 当左沿，自己的 BOX-X 由调用方加；
叶盒（TEXT-BOX）自己加 BOX-X。返回 (X . TEXT)。"
  (labels ((walk (b x)
             (cond ((typep b 'eikonal.typesetting:text-box)
                    (list (cons (+ x (eikonal.typesetting:box-x b))
                                (eikonal.typesetting:text-box-string b))))
                   ((typep b 'eikonal.typesetting:line-box)
                    (mapcan (lambda (c) (walk c x))
                            (eikonal.typesetting:line-box-boxes b)))
                   ((typep b 'eikonal.typesetting:vbox)
                    (mapcan (lambda (c) (walk c (+ x (eikonal.typesetting:box-x c))))
                            (eikonal.typesetting:vbox-children b)))
                   ((typep b 'eikonal.typesetting:hbox)
                    (mapcan (lambda (c) (walk c (+ x (eikonal.typesetting:box-x c))))
                            (eikonal.typesetting:hbox-children b)))
                   (t nil))))
    (first (walk box 0))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-block
                        :quote
                        (list (eikonal.document:make-text-run "structured"))
                        :attributes nil)
                       (eikonal.document:make-text-run "tail"))))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 300
                :paragraph-style (lambda (paragraph width &optional base)
                                   (declare (ignore paragraph width base))
                                   (list :width 260
                                         :align :right
                                         :align-width 295
                                         :group :probe))))
       (index (eikonal.typesetting:layout-page-line-index layout))
       (block (loop for i below (eikonal.typesetting:line-index-count index)
                    for line = (eikonal.typesetting:line-index-line index i)
                    for found = (find-if
                                 (lambda (b)
                                   (typep b 'eikonal.typesetting:block-box))
                                 (eikonal.typesetting:line-box-boxes line))
                    when found return found))
       (block-x (and block (eikonal.typesetting:box-x block)))
       (inner (and block (painted-text-x block))))
  (check "场景：块所在行有正位移（组右对齐）"
         (and block-x (> block-x 50))
         (format nil "block-x=~a" block-x))
  (when (and block inner)
    (let* ((expected (+ block-x (car inner)))
           (drawn nil))
      (let ((eikonal.typesetting:*paint-block-frames* nil)
            (*recorded-texts* nil))
        (eikonal.typesetting.clim:paint-typeset-layout
         layout nil :x 0 :y 0 :painter
         (eikonal.typesetting.clim:make-typeset-painter :stream nil :x 0 :y 0))
        (setf drawn (cdr (assoc (cdr inner) *recorded-texts* :test #'string=))))
      (check "块内文字按块自己的 X 画出（不在版面左缘）"
             (and drawn (>= drawn (- expected 0.5)))
             (format nil "drawn=~a expected=~a block-x=~a inner=~a"
                     drawn expected block-x (car inner)))
      (check "块内文字落点与块框 X 一致（不缺块自身 BOX-X、不重复加）"
             (and drawn
                  (<= (abs (- drawn expected)) 0.5)
                  (not (< drawn block-x)))
             (format nil "drawn=~a expected=~a block-x=~a"
                     drawn expected block-x)))))

(format t "~&@@@ USER-BUBBLE-BLOCK-ALIGN：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ USER-BUBBLE-BLOCK-ALIGN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ USER-BUBBLE-BLOCK-ALIGN-FAILED~%") (uiop:quit 1)))
